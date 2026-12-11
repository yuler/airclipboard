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
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

const maxBodyBytes = 98304

type Status struct {
	Connected      bool   `json:"connected"`
	Paused         bool   `json:"paused"`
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
	TS     int64  `json:"ts"`
}

type Daemon struct {
	cfg        *config.Config
	channelID  string
	encKey     []byte
	clip       clipboard.Provider
	client     *transport.Client
	socketPath string

	connected atomic.Bool
	paused    atomic.Bool

	mu             sync.Mutex
	seenIDs        map[string]time.Time
	lastClipHash   string
	latestEnvelope *crypto.WireEnvelope
	lastSyncUnix   int64
	lastSyncSender string
	directAddr     string

	sseMu   sync.Mutex
	sseSubs map[chan Event]struct{}
}

func New(cfg *config.Config, clip clipboard.Provider, socketPath string) (*Daemon, error) {
	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		return nil, err
	}
	if clip == nil {
		clip = clipboard.NewSystemProvider()
	}
	return &Daemon{
		cfg:        cfg,
		channelID:  chID,
		encKey:     encKey,
		clip:       clip,
		client:     transport.NewClient(cfg.RelayURL, cfg.RelayToken, cfg.DirectEndpoints),
		socketPath: socketPath,
		seenIDs:    make(map[string]time.Time),
		sseSubs:    make(map[chan Event]struct{}),
	}, nil
}

func (d *Daemon) DirectAddr() string {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.directAddr
}

func (d *Daemon) Status() Status {
	d.mu.Lock()
	defer d.mu.Unlock()
	prefix := d.channelID
	if len(prefix) > 10 {
		prefix = prefix[:10]
	}
	return Status{
		Connected:      d.connected.Load(),
		Paused:         d.paused.Load(),
		ChannelPrefix:  prefix,
		RelayURL:       d.cfg.RelayURL,
		DirectAddr:     d.directAddr,
		DeviceName:     d.cfg.DeviceName,
		LastSyncUnix:   d.lastSyncUnix,
		LastSyncSender: d.lastSyncSender,
	}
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
	if env.SenderID == d.cfg.SenderID {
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
	d.mu.Lock()
	d.lastClipHash = hash
	d.lastSyncUnix = time.Now().UTC().Unix()
	d.lastSyncSender = payload.Sender
	envCopy := env
	d.latestEnvelope = &envCopy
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
	env, err := crypto.EncryptEnvelope(d.encKey, d.channelID, d.cfg.SenderID, d.cfg.DeviceName, text)
	if err != nil {
		return transport.PushResult{}, err
	}
	d.markSeen(env.ID)

	d.mu.Lock()
	d.lastClipHash = clipboard.HashText(text)
	envCopy := env
	d.latestEnvelope = &envCopy
	d.mu.Unlock()

	res, err := d.client.Push(ctx, d.channelID, env)
	if err != nil {
		return res, err
	}
	d.mu.Lock()
	d.lastSyncUnix = time.Now().UTC().Unix()
	d.lastSyncSender = d.cfg.DeviceName
	d.mu.Unlock()
	d.emit(Event{Type: "clipboard_sent", Sender: d.cfg.DeviceName, Route: res.Route})
	return res, nil
}

func (d *Daemon) PullLatest(ctx context.Context) (*crypto.PlaintextPayload, string, error) {
	env, route, err := d.client.Pull(ctx, d.channelID, false)
	if err != nil || env == nil {
		return nil, route, err
	}
	payload, err := crypto.DecryptEnvelope(d.encKey, d.channelID, *env)
	if err != nil {
		return nil, route, err
	}
	d.mu.Lock()
	d.lastClipHash = clipboard.HashText(payload.Text)
	d.lastSyncUnix = time.Now().UTC().Unix()
	d.lastSyncSender = payload.Sender
	d.mu.Unlock()
	_ = d.clip.Write(payload.Text)
	d.emit(Event{Type: "clipboard_received", Sender: payload.Sender, Route: route})
	return &payload, route, nil
}

type GuestSessionResult struct {
	GuestURL  string `json:"guest_url"`
	ChannelID string `json:"channel_id"`
	Mode      string `json:"mode"`
	ExpiresAt int64  `json:"expires_at"`
}

func (d *Daemon) CreateGuest(ctx context.Context, mode string, ttlSeconds int, text string) (*GuestSessionResult, error) {
	if mode != "write-only" && mode != "read-once" {
		return nil, fmt.Errorf("invalid guest mode %q (expected write-only or read-once)", mode)
	}
	if ttlSeconds <= 0 {
		ttlSeconds = 600
	}
	gCh, gKeyB64, err := crypto.GenerateGuestKeys()
	if err != nil {
		return nil, err
	}
	gKey, err := crypto.DecodeB64URL(gKeyB64)
	if err != nil {
		return nil, err
	}

	var initialEnv *crypto.WireEnvelope
	if mode == "read-once" {
		if text == "" {
			text, err = d.clip.Read()
			if err != nil {
				return nil, err
			}
		}
		if text == "" {
			return nil, errors.New("read-once guest channel requires text or non-empty clipboard")
		}
		env, err := crypto.EncryptEnvelope(gKey, gCh, d.cfg.SenderID, d.cfg.DeviceName, text)
		if err != nil {
			return nil, err
		}
		initialEnv = &env
	}

	resp, err := d.client.RegisterGuest(ctx, transport.GuestCreateRequest{
		ChannelID:  gCh,
		Mode:       mode,
		TTLSeconds: ttlSeconds,
		Envelope:   initialEnv,
	})
	if err != nil {
		return nil, err
	}

	if mode == "write-only" {
		go func() {
			subCtx, cancel := context.WithTimeout(context.Background(), time.Duration(ttlSeconds)*time.Second)
			defer cancel()
			transport.SubscribeLoop(subCtx, d.cfg.RelayURL, d.cfg.RelayToken, gCh, func(env crypto.WireEnvelope) {
				_ = d.handleIncoming(gKey, gCh, env, "guest")
			}, nil)
		}()
	}

	modeShort := "w"
	if mode == "read-once" {
		modeShort = "r"
	}
	guestURL := fmt.Sprintf("%s/guest#c=%s&k=%s&m=%s", strings.TrimRight(d.cfg.RelayURL, "/"), gCh, gKeyB64, modeShort)
	return &GuestSessionResult{
		GuestURL:  guestURL,
		ChannelID: gCh,
		Mode:      mode,
		ExpiresAt: resp.ExpiresAt,
	}, nil
}

func (d *Daemon) directMux() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"status":    "ok",
			"v":         crypto.ProtocolVersion,
			"sender_id": d.cfg.SenderID,
		})
	})
	mux.HandleFunc("POST /push", func(w http.ResponseWriter, r *http.Request) {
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
		if err := d.handleIncoming(d.encKey, d.channelID, env, "direct"); err != nil {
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

func (d *Daemon) socketMux(rootCtx context.Context) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /status", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(d.Status())
	})
	mux.HandleFunc("POST /pause", func(w http.ResponseWriter, r *http.Request) {
		d.paused.Store(true)
		d.emit(Event{Type: "status_changed"})
		_ = json.NewEncoder(w).Encode(d.Status())
	})
	mux.HandleFunc("POST /resume", func(w http.ResponseWriter, r *http.Request) {
		d.paused.Store(false)
		d.emit(Event{Type: "status_changed"})
		_ = json.NewEncoder(w).Encode(d.Status())
	})
	mux.HandleFunc("POST /push", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Text string `json:"text"`
		}
		_ = json.NewDecoder(r.Body).Decode(&body)
		res, err := d.PushText(r.Context(), body.Text)
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadGateway)
			return
		}
		_ = json.NewEncoder(w).Encode(res)
	})
	mux.HandleFunc("POST /pull", func(w http.ResponseWriter, r *http.Request) {
		payload, route, err := d.PullLatest(r.Context())
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadGateway)
			return
		}
		if payload == nil {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"payload": payload, "route": route})
	})
	mux.HandleFunc("POST /guest", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Mode       string `json:"mode"`
			TTLSeconds int    `json:"ttl_seconds"`
			Text       string `json:"text"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		res, err := d.CreateGuest(rootCtx, req.Mode, req.TTLSeconds, req.Text)
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadGateway)
			return
		}
		_ = json.NewEncoder(w).Encode(res)
	})
	mux.HandleFunc("GET /events", func(w http.ResponseWriter, r *http.Request) {
		flusher, ok := w.(http.Flusher)
		if !ok {
			http.Error(w, "streaming unsupported", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "text/event-stream")
		w.Header().Set("Cache-Control", "no-cache")
		w.Header().Set("Connection", "keep-alive")

		ch := make(chan Event, 16)
		d.sseMu.Lock()
		d.sseSubs[ch] = struct{}{}
		d.sseMu.Unlock()
		defer func() {
			d.sseMu.Lock()
			delete(d.sseSubs, ch)
			d.sseMu.Unlock()
		}()

		for {
			select {
			case <-r.Context().Done():
				return
			case ev := <-ch:
				raw, _ := json.Marshal(ev)
				_, _ = fmt.Fprintf(w, "data: %s\n\n", raw)
				flusher.Flush()
			}
		}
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
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if d.paused.Load() || !changed() {
				continue
			}
			text, err := d.clip.Read()
			if err != nil || text == "" || len(text) > crypto.MaxTextBytes {
				continue
			}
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

func (d *Daemon) Run(ctx context.Context) error {
	listenAddr := d.cfg.ListenAddr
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
	go func() { _ = directSrv.Serve(directLn) }()

	var sockSrv *http.Server
	if d.socketPath != "" {
		if err := os.MkdirAll(filepath.Dir(d.socketPath), 0o700); err != nil {
			_ = directLn.Close()
			return err
		}
		_ = os.Remove(d.socketPath)
		sockLn, err := net.Listen("unix", d.socketPath)
		if err != nil {
			_ = directLn.Close()
			return fmt.Errorf("unix socket failed at %s: %w", d.socketPath, err)
		}
		_ = os.Chmod(d.socketPath, 0o600)
		sockSrv = &http.Server{Handler: d.socketMux(ctx)}
		go func() { _ = sockSrv.Serve(sockLn) }()
	}

	if d.cfg.RelayURL != "" {
		go transport.SubscribeLoop(ctx, d.cfg.RelayURL, d.cfg.RelayToken, d.channelID, func(env crypto.WireEnvelope) {
			_ = d.handleIncoming(d.encKey, d.channelID, env, "relay")
		}, func(ok bool) {
			d.connected.Store(ok)
			d.emit(Event{Type: "status_changed"})
		})
	}

	go d.watchClipboard(ctx)

	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	_ = directSrv.Shutdown(shutdownCtx)
	if sockSrv != nil {
		_ = sockSrv.Shutdown(shutdownCtx)
		_ = os.Remove(d.socketPath)
	}
	return nil
}
