package daemon

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"sync/atomic"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

const (
	APIVersion   = 2
	maxBodyBytes = 98304
)

// Version is reported as daemon_version in GET /status; override at build time via -ldflags.
var Version = "dev"

var ErrNotPaired = errors.New("device is not paired")

type Status struct {
	APIVersion     int    `json:"api_version"`
	DaemonVersion  string `json:"daemon_version"`
	Paired         bool   `json:"paired"`
	Connected      bool   `json:"connected"`
	Paused         bool   `json:"paused"`
	Route          string `json:"route"`
	ChannelPrefix  string `json:"channel_prefix"`
	RelayURL       string `json:"relay_url"`
	DirectAddr     string `json:"direct_addr"`
	DeviceName     string `json:"device_name"`
	LastSyncUnix   int64  `json:"last_sync_unix,omitempty"`
	LastSyncSender string `json:"last_sync_sender,omitempty"`
}

type Event struct {
	Type   string `json:"type"`
	Sender string `json:"sender,omitempty"`
	Route  string `json:"route,omitempty"`
	Reason string `json:"reason,omitempty"`
	Size   int    `json:"size,omitempty"`
	TS     int64  `json:"ts"`
}

type Daemon struct {
	clip       clipboard.Provider
	socketPath string
	configPath string

	connected atomic.Bool
	paused    atomic.Bool
	syncGen   atomic.Uint64

	mu             sync.Mutex
	cfg            *config.Config
	channelID      string
	encKey         []byte
	client         *transport.Client
	seenIDs        map[string]time.Time
	lastClipHash   string
	latestEnvelope *crypto.WireEnvelope
	lastSyncUnix   int64
	lastSyncSender string
	lastRoute      string
	directAddr     string
	recent         []RecentPayload
	guests         map[string]*activeGuest

	syncMu          sync.Mutex
	runCtx          context.Context
	syncCancel      context.CancelFunc
	mdnsDone        chan struct{}
	directSrv       *http.Server
	mdnsAdv         mdnsAdvertiser
	mdnsRefresh     time.Duration
	mdnsNetResolver func(boundAddr net.Addr) (ifaces []net.Interface, ips []string, skip bool)

	sseMu   sync.Mutex
	sseSubs map[chan Event]struct{}
}

// New creates a Headless Daemon. If cfg is nil, the daemon starts in unpaired mode
// (socket up, sync loops idle) until paired via POST /init or POST /pair.
func New(cfg *config.Config, clip clipboard.Provider, socketPath string) (*Daemon, error) {
	if clip == nil {
		clip = clipboard.NewSystemProvider()
	}
	d := &Daemon{
		clip:       clip,
		socketPath: socketPath,
		seenIDs:    make(map[string]time.Time),
		guests:     make(map[string]*activeGuest),
		sseSubs:    make(map[chan Event]struct{}),
	}
	if cfg != nil {
		if err := d.applyConfigLocked(cfg); err != nil {
			return nil, err
		}
	}
	return d, nil
}

func (d *Daemon) SetConfigPath(path string) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.configPath = path
}

func (d *Daemon) applyConfigLocked(cfg *config.Config) error {
	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		return err
	}
	cfgCopy := *cfg
	if cfgCopy.ListenAddr == "" {
		cfgCopy.ListenAddr = ":47890"
	}
	d.cfg = &cfgCopy
	d.channelID = chID
	d.encKey = encKey
	d.client = transport.NewClient(cfgCopy.RelayURL, cfgCopy.RelayToken, cfgCopy.DirectEndpoints)
	d.seenIDs = make(map[string]time.Time)
	d.latestEnvelope = nil
	d.lastSyncUnix = 0
	d.lastSyncSender = ""
	d.lastRoute = ""
	d.recent = nil
	d.cancelAllGuestsLocked()
	return nil
}

func (d *Daemon) currentConfig() (cfg *config.Config, chID string, encKey []byte, client *transport.Client) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.cfg == nil {
		return nil, "", nil, nil
	}
	c := *d.cfg
	return &c, d.channelID, d.encKey, d.client
}

func (d *Daemon) DirectAddr() string {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.directAddr
}

func (d *Daemon) Status() Status {
	d.mu.Lock()
	defer d.mu.Unlock()
	st := Status{
		APIVersion:     APIVersion,
		DaemonVersion:  Version,
		Paired:         d.cfg != nil,
		Connected:      d.connected.Load(),
		Paused:         d.paused.Load(),
		DirectAddr:     d.directAddr,
		LastSyncUnix:   d.lastSyncUnix,
		LastSyncSender: d.lastSyncSender,
	}
	if d.cfg != nil {
		prefix := d.channelID
		if len(prefix) > 10 {
			prefix = prefix[:10]
		}
		st.ChannelPrefix = prefix
		st.RelayURL = d.cfg.RelayURL
		st.DeviceName = d.cfg.DeviceName
		if d.lastRoute != "" {
			st.Route = d.lastRoute
		} else if st.Connected {
			st.Route = "relay_connected"
		}
	}
	return st
}

func (d *Daemon) emit(ev Event) {
	if ev.TS == 0 {
		ev.TS = time.Now().UTC().Unix()
	}
	d.sseMu.Lock()
	defer d.sseMu.Unlock()
	for ch := range d.sseSubs {
		select {
		case ch <- ev:
		default:
		}
	}
}

func (d *Daemon) markSeen(id string) bool {
	d.mu.Lock()
	defer d.mu.Unlock()
	now := time.Now()
	if len(d.seenIDs) > 512 {
		for k, ts := range d.seenIDs {
			if now.Sub(ts) > 10*time.Minute {
				delete(d.seenIDs, k)
			}
		}
	}
	if _, exists := d.seenIDs[id]; exists {
		return false
	}
	d.seenIDs[id] = now
	return true
}

func (d *Daemon) handleIncoming(key []byte, channelID string, env crypto.WireEnvelope, route string) error {
	cfg, _, _, _ := d.currentConfig()
	if cfg == nil {
		return ErrNotPaired
	}
	if env.SenderID == cfg.SenderID {
		return nil // echo-loop prevention
	}
	if !d.markSeen(env.ID) {
		return nil // cross-tier deduplication
	}
	payload, err := crypto.DecryptEnvelope(key, channelID, env)
	if err != nil {
		return err
	}
	if len(payload.Text) > crypto.MaxTextBytes {
		return errors.New("decrypted text exceeds 64 KiB cap")
	}

	hash := clipboard.HashText(payload.Text)
	nowUnix := time.Now().UTC().Unix()
	d.mu.Lock()
	d.lastClipHash = hash
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = payload.Sender
	d.lastRoute = route
	envCopy := env
	d.latestEnvelope = &envCopy
	d.recordRecentLocked(RecentPayload{
		ID:        env.ID,
		Text:      payload.Text,
		Sender:    payload.Sender,
		Direction: "received",
		Route:     route,
		TS:        nowUnix,
	})
	d.mu.Unlock()

	if err := d.clip.Write(payload.Text); err != nil {
		return err
	}
	evType := "clipboard_received"
	if route == "guest" {
		evType = "guest_received"
	}
	d.emit(Event{Type: evType, Sender: payload.Sender, Route: route})
	return nil
}

func (d *Daemon) PushText(ctx context.Context, text string) (transport.PushResult, error) {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return transport.PushResult{}, ErrNotPaired
	}
	if text == "" {
		var err error
		text, err = d.clip.Read()
		if err != nil {
			return transport.PushResult{}, err
		}
	}
	if text == "" {
		return transport.PushResult{}, errors.New("clipboard is empty")
	}
	env, err := crypto.EncryptEnvelope(encKey, chID, cfg.SenderID, cfg.DeviceName, text)
	if err != nil {
		return transport.PushResult{}, err
	}
	d.markSeen(env.ID)

	d.mu.Lock()
	d.lastClipHash = clipboard.HashText(text)
	envCopy := env
	d.latestEnvelope = &envCopy
	d.mu.Unlock()

	res, err := client.Push(ctx, chID, env)
	if err != nil {
		return res, err
	}
	nowUnix := time.Now().UTC().Unix()
	d.mu.Lock()
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = cfg.DeviceName
	d.lastRoute = res.Route
	d.recordRecentLocked(RecentPayload{
		ID:        env.ID,
		Text:      text,
		Sender:    cfg.DeviceName,
		Direction: "sent",
		Route:     res.Route,
		TS:        nowUnix,
	})
	d.mu.Unlock()
	d.emit(Event{Type: "clipboard_sent", Sender: cfg.DeviceName, Route: res.Route})
	return res, nil
}

func (d *Daemon) PullLatest(ctx context.Context) (*crypto.PlaintextPayload, string, error) {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return nil, "", ErrNotPaired
	}
	env, route, err := client.Pull(ctx, chID, false)
	if err != nil || env == nil {
		return nil, route, err
	}
	payload, err := crypto.DecryptEnvelope(encKey, chID, *env)
	if err != nil {
		return nil, route, err
	}
	nowUnix := time.Now().UTC().Unix()
	d.mu.Lock()
	d.lastClipHash = clipboard.HashText(payload.Text)
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = payload.Sender
	d.lastRoute = route
	d.recordRecentLocked(RecentPayload{
		ID:        env.ID,
		Text:      payload.Text,
		Sender:    payload.Sender,
		Direction: "received",
		Route:     route,
		TS:        nowUnix,
	})
	d.mu.Unlock()
	_ = d.clip.Write(payload.Text)
	d.emit(Event{Type: "clipboard_received", Sender: payload.Sender, Route: route})
	return &payload, route, nil
}

func (d *Daemon) directMux() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		cfg, _, _, _ := d.currentConfig()
		senderID := ""
		if cfg != nil {
			senderID = cfg.SenderID
		}
		_ = json.NewEncoder(w).Encode(map[string]any{
			"status":    "ok",
			"v":         crypto.ProtocolVersion,
			"sender_id": senderID,
		})
	})
	mux.HandleFunc("POST /push", func(w http.ResponseWriter, r *http.Request) {
		cfg, chID, encKey, _ := d.currentConfig()
		if cfg == nil {
			http.Error(w, ErrNotPaired.Error(), http.StatusConflict)
			return
		}
		body, err := io.ReadAll(io.LimitReader(r.Body, maxBodyBytes+1))
		if err != nil || len(body) > maxBodyBytes {
			http.Error(w, "payload too large", http.StatusRequestEntityTooLarge)
			return
		}
		var env crypto.WireEnvelope
		if err := json.Unmarshal(body, &env); err != nil || env.V != crypto.ProtocolVersion {
			http.Error(w, "invalid envelope", http.StatusBadRequest)
			return
		}
		if err := d.handleIncoming(encKey, chID, env, "direct"); err != nil {
			http.Error(w, err.Error(), http.StatusForbidden)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"ok": true, "id": env.ID})
	})
	mux.HandleFunc("GET /latest", func(w http.ResponseWriter, r *http.Request) {
		d.mu.Lock()
		env := d.latestEnvelope
		d.mu.Unlock()
		if env == nil {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(env)
	})
	return mux
}

func (d *Daemon) watchClipboard(ctx context.Context) {
	changed := newChangeGate(d.clip)
	if initial, err := d.clip.Read(); err == nil && initial != "" {
		d.mu.Lock()
		d.lastClipHash = clipboard.HashText(initial)
		d.mu.Unlock()
	}
	ticker := time.NewTicker(500 * time.Millisecond)
	defer ticker.Stop()
	var (
		lastSkippedHash  string
		lastWasConcealed bool
	)
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if d.paused.Load() || !changed() {
				continue
			}
			text, err := d.clip.Read()
			if err != nil {
				if errors.Is(err, clipboard.ErrConcealed) {
					if !lastWasConcealed {
						lastWasConcealed = true
						lastSkippedHash = ""
						d.emit(Event{Type: "payload_skipped", Reason: "concealed"})
					}
				}
				continue
			}
			lastWasConcealed = false
			if text == "" {
				lastSkippedHash = ""
				continue
			}
			if len(text) > crypto.MaxTextBytes {
				hash := clipboard.HashText(text)
				if hash != lastSkippedHash {
					lastSkippedHash = hash
					d.emit(Event{Type: "payload_skipped", Reason: "too_large", Size: len(text)})
				}
				continue
			}
			lastSkippedHash = ""
			hash := clipboard.HashText(text)
			d.mu.Lock()
			same := hash == d.lastClipHash
			d.mu.Unlock()
			if same {
				continue
			}
			_, _ = d.PushText(ctx, text)
		}
	}
}

func (d *Daemon) stopSyncLoopsLocked() {
	if d.syncCancel != nil {
		d.syncCancel()
		d.syncCancel = nil
	}
	if d.mdnsDone != nil {
		<-d.mdnsDone
		d.mdnsDone = nil
	}
	if d.directSrv != nil {
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
		_ = d.directSrv.Shutdown(shutdownCtx)
		cancel()
		d.directSrv = nil
	}
	d.connected.Store(false)
	d.mu.Lock()
	d.directAddr = ""
	d.cancelAllGuestsLocked()
	d.mu.Unlock()
}

func (d *Daemon) startSyncLoopsLocked() error {
	if d.runCtx == nil {
		return nil
	}
	cfg, chID, encKey, _ := d.currentConfig()
	if cfg == nil {
		return nil
	}

	listenAddr := cfg.ListenAddr
	if listenAddr == "" {
		listenAddr = ":47890"
	}
	directLn, err := net.Listen("tcp", listenAddr)
	if err != nil {
		return fmt.Errorf("direct listener failed on %s: %w", listenAddr, err)
	}
	d.mu.Lock()
	d.directAddr = directLn.Addr().String()
	d.mu.Unlock()

	directSrv := &http.Server{Handler: d.directMux()}
	d.directSrv = directSrv
	go func() { _ = directSrv.Serve(directLn) }()

	syncCtx, syncCancel := context.WithCancel(d.runCtx)
	d.syncCancel = syncCancel
	gen := d.syncGen.Add(1)

	if cfg.RelayURL != "" {
		go transport.SubscribeLoop(syncCtx, cfg.RelayURL, cfg.RelayToken, chID, func(env crypto.WireEnvelope) {
			_ = d.handleIncoming(encKey, chID, env, "relay")
		}, func(ok bool) {
			if d.syncGen.Load() != gen {
				return
			}
			d.connected.Store(ok)
			d.emit(Event{Type: "status_changed"})
		})
	}
	go d.watchClipboard(syncCtx)
	mdnsDone := make(chan struct{})
	d.mdnsDone = mdnsDone
	go func() {
		defer close(mdnsDone)
		d.runMDNSLoop(syncCtx, directLn.Addr(), cfg.DeviceName, cfg.SenderID)
	}()
	return nil
}

func (d *Daemon) restartSyncLoops() error {
	d.syncMu.Lock()
	defer d.syncMu.Unlock()
	d.stopSyncLoopsLocked()
	return d.startSyncLoopsLocked()
}

func (d *Daemon) Run(ctx context.Context) error {
	d.syncMu.Lock()
	d.runCtx = ctx
	err := d.startSyncLoopsLocked()
	d.syncMu.Unlock()
	if err != nil {
		return err
	}

	var sockSrv *http.Server
	if d.socketPath != "" {
		if err := os.MkdirAll(filepath.Dir(d.socketPath), 0o700); err != nil {
			d.syncMu.Lock()
			d.stopSyncLoopsLocked()
			d.syncMu.Unlock()
			return err
		}
		_ = os.Remove(d.socketPath)
		sockLn, err := net.Listen("unix", d.socketPath)
		if err != nil {
			d.syncMu.Lock()
			d.stopSyncLoopsLocked()
			d.syncMu.Unlock()
			return fmt.Errorf("unix socket failed at %s: %w", d.socketPath, err)
		}
		_ = os.Chmod(d.socketPath, 0o600)
		sockSrv = &http.Server{Handler: d.socketMux(ctx)}
		go func() { _ = sockSrv.Serve(sockLn) }()
	}

	<-ctx.Done()
	d.syncMu.Lock()
	d.stopSyncLoopsLocked()
	d.syncMu.Unlock()
	if sockSrv != nil {
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		_ = sockSrv.Shutdown(shutdownCtx)
		_ = os.Remove(d.socketPath)
	}
	return nil
}
