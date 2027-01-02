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
	"sort"
	"sync"
	"sync/atomic"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

const (
	APIVersion   = 3
	maxBodyBytes = crypto.MaxEnvelopeBytes
)

// Version is reported as daemon_version in GET /status; override at build time via -ldflags.
var Version = "dev"

// Channel records which release line built this binary ("cli", "desktop", or "dev");
// override at build time via -ldflags.
var Channel = "dev"

var ErrNotPaired = errors.New("device is not paired")

type PeerInfo struct {
	SenderID     string `json:"sender_id"`
	Name         string `json:"name"`
	Route        string `json:"route"`
	LastSeenUnix int64  `json:"last_seen_unix"`
}

type GroupSummary struct {
	ID            string `json:"id"`
	Name          string `json:"name"`
	ChannelPrefix string `json:"channel_prefix"`
	RelayURL      string `json:"relay_url"`
	Active        bool   `json:"active"`
}

type Status struct {
	APIVersion            int            `json:"api_version"`
	DaemonVersion         string         `json:"daemon_version"`
	Paired                bool           `json:"paired"`
	Connected             bool           `json:"connected"`
	Paused                bool           `json:"paused"`
	Route                 string         `json:"route"`
	ChannelPrefix         string         `json:"channel_prefix"`
	RelayURL              string         `json:"relay_url"`
	RelayTokenSet         bool           `json:"relay_token_set,omitempty"`
	ListenAddr            string         `json:"listen_addr,omitempty"`
	DirectAddr            string         `json:"direct_addr"`
	DirectReady           bool           `json:"direct_ready"`
	DirectError           string         `json:"direct_error,omitempty"`
	DirectFirewallWarning string         `json:"direct_firewall_warning,omitempty"`
	LANIP                 string         `json:"lan_ip,omitempty"`
	DeviceName            string         `json:"device_name"`
	GroupName             string         `json:"group_name,omitempty"`
	ActiveGroupID         string         `json:"active_group_id,omitempty"`
	Groups                []GroupSummary `json:"groups,omitempty"`
	AutoBroadcast         bool           `json:"auto_broadcast"`
	AutoWriteClipboard    bool           `json:"auto_write_clipboard"`
	LastSyncUnix          int64          `json:"last_sync_unix,omitempty"`
	LastSyncSender        string         `json:"last_sync_sender,omitempty"`
	Peers                 []PeerInfo     `json:"peers,omitempty"`
}

type Event struct {
	Type           string `json:"type"`
	Sender         string `json:"sender,omitempty"`
	Route          string `json:"route,omitempty"`
	Reason         string `json:"reason,omitempty"`
	Size           int    `json:"size,omitempty"`
	DeliveredCount int    `json:"delivered_count,omitempty"`
	Queued         bool   `json:"queued,omitempty"`
	BatchID        string `json:"batch_id,omitempty"`
	BatchIndex     int    `json:"batch_index,omitempty"`
	BatchTotal     int    `json:"batch_total,omitempty"`
	TS             int64  `json:"ts"`
}

type Daemon struct {
	clip          clipboard.Provider
	socketPath    string
	configPath    string
	inboxDir      string
	mediaCacheDir string

	connected atomic.Bool
	paused    atomic.Bool
	syncGen   atomic.Uint64

	mu               sync.Mutex
	cfg              *config.Config
	channelID        string
	encKey           []byte
	client           *transport.Client
	seenIDs          map[string]time.Time
	lastClipHash     string
	lastImageHashes  [2]string
	latestEnvelope   *crypto.WireEnvelope
	historyEnvelopes []crypto.WireEnvelope
	deletedIDs       map[string]struct{}
	clearBeforeTS    int64
	lastSyncUnix     int64
	lastSyncSender   string
	lastRoute        string
	directAddr       string
	directError      string
	peers            map[string]PeerInfo
	recent           []RecentPayload
	blobs            map[string]string
	guests           map[string]*activeGuest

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
	wsHub   *wsHub

	blobUploadSem           chan struct{}
	allowLoopbackDirectURLs bool
}

// New creates a Headless Daemon. If cfg is nil, the daemon starts in unpaired mode
// (socket up, sync loops idle) until paired via POST /init or POST /pair.
func New(cfg *config.Config, clip clipboard.Provider, socketPath string) (*Daemon, error) {
	if clip == nil {
		clip = clipboard.NewSystemProvider()
	}
	d := &Daemon{
		clip:          clip,
		socketPath:    socketPath,
		seenIDs:       make(map[string]time.Time),
		peers:         make(map[string]PeerInfo),
		blobs:         make(map[string]string),
		guests:        make(map[string]*activeGuest),
		sseSubs:       make(map[chan Event]struct{}),
		wsHub:         newWSHub(),
		blobUploadSem: make(chan struct{}, maxBlobUploadConcurrency),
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
	cfgCopy.EnsureGroups()
	if cfgCopy.ListenAddr == "" {
		cfgCopy.ListenAddr = ":47890"
	}
	d.cfg = &cfgCopy
	d.channelID = chID
	d.encKey = encKey
	d.client = transport.NewClient(cfgCopy.RelayURL, cfgCopy.RelayToken, cfgCopy.DirectEndpoints)
	d.seenIDs = make(map[string]time.Time)
	d.latestEnvelope = nil
	d.historyEnvelopes = nil
	d.deletedIDs = make(map[string]struct{})
	d.clearBeforeTS = 0
	d.lastSyncUnix = 0
	d.lastSyncSender = ""
	d.lastRoute = ""
	d.directError = ""
	d.peers = make(map[string]PeerInfo)
	for _, item := range d.recent {
		d.removeMediaCacheFileLocked(item.SavedPath)
	}
	d.recent = nil
	d.blobs = make(map[string]string)
	d.lastImageHashes = [2]string{}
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
	peers := make([]PeerInfo, 0, len(d.peers))
	for _, p := range d.peers {
		peers = append(peers, p)
	}
	sort.Slice(peers, func(i, j int) bool {
		return peers[i].LastSeenUnix > peers[j].LastSeenUnix
	})
	st := Status{
		APIVersion:            APIVersion,
		DaemonVersion:         Version,
		Paired:                d.cfg != nil,
		Connected:             d.connected.Load(),
		Paused:                d.paused.Load(),
		DirectAddr:            d.directAddr,
		DirectReady:           d.directAddr != "" && d.directError == "",
		DirectError:           d.directError,
		DirectFirewallWarning: "",
		LANIP:                 config.PrimaryLANIP(),
		LastSyncUnix:          d.lastSyncUnix,
		LastSyncSender:        d.lastSyncSender,
		Peers:                 peers,
	}
	if d.cfg != nil {
		prefix := d.channelID
		if len(prefix) > 10 {
			prefix = prefix[:10]
		}
		st.ChannelPrefix = prefix
		st.RelayURL = d.cfg.RelayURL
		st.RelayTokenSet = d.cfg.RelayToken != ""
		st.ListenAddr = d.cfg.ListenAddr
		st.DeviceName = d.cfg.DeviceName
		st.GroupName = d.cfg.GroupName
		st.ActiveGroupID = d.cfg.ActiveGroupID
		st.AutoBroadcast = d.cfg.AutoBroadcast
		st.AutoWriteClipboard = d.cfg.ShouldAutoWriteClipboard()
		if len(d.cfg.Groups) > 0 {
			st.Groups = make([]GroupSummary, 0, len(d.cfg.Groups))
			for _, g := range d.cfg.Groups {
				gPrefix := ""
				if ms, err := crypto.DecodeB64URL(g.MasterSecret); err == nil {
					if gch, _, err := crypto.DeriveKeys(ms); err == nil {
						if len(gch) > 10 {
							gPrefix = gch[:10]
						} else {
							gPrefix = gch
						}
					}
				}
				st.Groups = append(st.Groups, GroupSummary{
					ID:            g.ID,
					Name:          g.Name,
					ChannelPrefix: gPrefix,
					RelayURL:      g.RelayURL,
					Active:        g.ID == d.cfg.ActiveGroupID,
				})
			}
		}
		if st.DirectReady {
			addr := st.DirectAddr
			if addr == "" {
				addr = st.ListenAddr
			}
			st.DirectFirewallWarning = checkDirectFirewallWarning(addr)
		}
		if d.lastRoute != "" {
			st.Route = d.lastRoute
		} else if st.Connected {
			st.Route = "relay_connected"
		} else if st.DirectReady {
			st.Route = "direct"
		}
	}
	return st
}

func (d *Daemon) recordPeerLocked(senderID, name, route string, ts int64) (isNew bool) {
	if senderID == "" {
		return false
	}
	if d.peers == nil {
		d.peers = make(map[string]PeerInfo)
	}
	prev, existed := d.peers[senderID]
	if !existed && len(d.peers) >= maxPeers {
		var oldestID string
		var oldestTS int64
		for id, p := range d.peers {
			if oldestID == "" || p.LastSeenUnix < oldestTS {
				oldestID = id
				oldestTS = p.LastSeenUnix
			}
		}
		if oldestID != "" {
			delete(d.peers, oldestID)
		}
	}
	if name == "" {
		if existed && prev.Name != "" {
			name = prev.Name
		} else {
			name = "Device"
		}
	}
	d.peers[senderID] = PeerInfo{
		SenderID:     senderID,
		Name:         name,
		Route:        route,
		LastSeenUnix: ts,
	}
	return !existed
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
	return d.markSeenLocked(id)
}

func (d *Daemon) markSeenLocked(key string) bool {
	now := time.Now()
	if len(d.seenIDs) > 512 {
		for k, ts := range d.seenIDs {
			if now.Sub(ts) > 10*time.Minute {
				delete(d.seenIDs, k)
			}
		}
	}
	if _, exists := d.seenIDs[key]; exists {
		return false
	}
	if len(d.seenIDs) >= maxSeenIDs {
		var oldestKey string
		var oldestTS time.Time
		for k, ts := range d.seenIDs {
			if oldestKey == "" || ts.Before(oldestTS) {
				oldestKey = k
				oldestTS = ts
			}
		}
		if oldestKey != "" {
			delete(d.seenIDs, oldestKey)
		}
	}
	d.seenIDs[key] = now
	return true
}

func (d *Daemon) markEnvelopeSeen(env crypto.WireEnvelope) bool {
	digestKey := "ct:" + envelopeDigest(env)
	d.mu.Lock()
	defer d.mu.Unlock()
	if _, exists := d.seenIDs[env.ID]; exists {
		return false
	}
	if _, exists := d.seenIDs[digestKey]; exists {
		return false
	}
	d.markSeenLocked(env.ID)
	d.markSeenLocked(digestKey)
	return true
}

func (d *Daemon) handleIncoming(key []byte, channelID string, env crypto.WireEnvelope, route string) error {
	cfg, _, _, _ := d.currentConfig()
	if cfg == nil {
		return ErrNotPaired
	}
	if !crypto.ValidMessageID(env.ID) {
		return errors.New("invalid envelope id")
	}
	if env.SenderID == cfg.SenderID {
		return nil // echo-loop prevention
	}
	// Authenticate ciphertext BEFORE recording seenIDs so unauthenticated
	// messages cannot poison deduplication or grow seenIDs memory.
	payload, err := crypto.DecryptEnvelope(key, channelID, env)
	if err != nil {
		return err
	}
	if !d.markEnvelopeSeen(env) {
		return nil // cross-tier deduplication & ciphertext replay protection
	}
	// Restrict write-only guest senders to plain text and small inline media;
	// guests must never issue history control ops or LAN blob/batch metadata.
	if route == "guest" {
		if payload.Op != "" {
			return errors.New("guest channel cannot execute history control operations")
		}
		if payload.IsLANBlob() || payload.BlobID != "" || len(payload.DirectURLs) > 0 || payload.BatchID != "" {
			return errors.New("guest channel cannot send LAN blob or batch metadata")
		}
	}
	if payload.BatchID != "" && !crypto.ValidBlobID(payload.BatchID) {
		return errors.New("invalid batch_id")
	}
	if payload.IsLANBlob() && !crypto.ValidBlobID(payload.BlobID) {
		return errors.New("invalid blob_id")
	}
	payload.Thumbnail = sanitizeThumbnailBase64(payload.Thumbnail)
	nowUnix := time.Now().UTC().Unix()
	switch payload.Op {
	case crypto.OpDelete:
		d.mu.Lock()
		d.applyDeleteLocked(payload.TargetID)
		d.mu.Unlock()
		if route != "guest" {
			d.wsHub.BroadcastEnvelope(env)
		}
		d.emit(Event{Type: "history_changed", Sender: payload.Sender, Route: route})
		return nil
	case crypto.OpClear:
		ts := payload.TS
		if ts == 0 {
			ts = nowUnix
		}
		d.mu.Lock()
		d.applyClearLocked(ts)
		d.mu.Unlock()
		if route != "guest" {
			d.wsHub.BroadcastEnvelope(env)
		}
		d.emit(Event{Type: "history_changed", Sender: payload.Sender, Route: route})
		return nil
	}
	kind := payload.EffectiveKind()
	autoWrite := cfg.ShouldAutoWriteClipboard() && payload.BatchID == ""

	if kind == crypto.KindImage || kind == crypto.KindFile {
		itemTS := payload.TS
		if itemTS == 0 {
			itemTS = nowUnix
		}
		if payload.IsLANBlob() {
			d.mu.Lock()
			d.lastSyncUnix = nowUnix
			d.lastSyncSender = payload.Sender
			d.lastRoute = route
			if route != "guest" {
				d.recordPeerLocked(env.SenderID, payload.Sender, route, nowUnix)
			}
			envCopy := env
			d.latestEnvelope = &envCopy
			d.recordRecentLocked(d.recentFromLANBlobLocked(env.ID, payload, route, itemTS), &envCopy)
			d.mu.Unlock()
		} else {
			savedPath, byteSize, width, height, err := d.applyIncomingMedia(payload, env.ID, autoWrite)
			if err != nil {
				return err
			}
			d.mu.Lock()
			d.lastSyncUnix = nowUnix
			d.lastSyncSender = payload.Sender
			d.lastRoute = route
			if route != "guest" {
				d.recordPeerLocked(env.SenderID, payload.Sender, route, nowUnix)
			}
			envCopy := env
			d.latestEnvelope = &envCopy
			d.recordRecentLocked(RecentPayload{
				ID:         env.ID,
				Kind:       kind,
				Mime:       payload.Mime,
				Filename:   payload.Filename,
				ByteSize:   byteSize,
				Width:      width,
				Height:     height,
				BatchID:    payload.BatchID,
				BatchIndex: payload.BatchIndex,
				BatchTotal: payload.BatchTotal,
				SavedPath:  savedPath,
				Sender:     payload.Sender,
				Direction:  "received",
				Route:      route,
				TS:         itemTS,
			}, &envCopy)
			d.mu.Unlock()
		}
		if route != "guest" {
			d.wsHub.BroadcastEnvelope(env)
		}
		evType := "clipboard_received"
		if route == "guest" {
			evType = "guest_received"
		}
		d.emit(Event{
			Type:       evType,
			Sender:     payload.Sender,
			Route:      route,
			BatchID:    payload.BatchID,
			BatchIndex: payload.BatchIndex,
			BatchTotal: payload.BatchTotal,
		})
		return nil
	}

	if len(payload.Text) > crypto.MaxTextBytes {
		return errors.New("decrypted text exceeds 64 KiB cap")
	}

	hash := clipboard.HashText(payload.Text)
	d.mu.Lock()
	if autoWrite {
		d.lastClipHash = hash
	}
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = payload.Sender
	d.lastRoute = route
	if route != "guest" {
		d.recordPeerLocked(env.SenderID, payload.Sender, route, nowUnix)
	}
	envCopy := env
	d.latestEnvelope = &envCopy
	itemTS := payload.TS
	if itemTS == 0 {
		itemTS = nowUnix
	}
	d.recordRecentLocked(RecentPayload{
		ID:        env.ID,
		Text:      payload.Text,
		Sender:    payload.Sender,
		Direction: "received",
		Route:     route,
		TS:        itemTS,
	}, &envCopy)
	d.mu.Unlock()

	if autoWrite {
		if err := d.clip.Write(payload.Text); err != nil {
			return err
		}
	}
	if route != "guest" {
		d.wsHub.BroadcastEnvelope(env)
	}
	evType := "clipboard_received"
	if route == "guest" {
		evType = "guest_received"
	}
	d.emit(Event{Type: evType, Sender: payload.Sender, Route: route})
	return nil
}

func (d *Daemon) finalizePushDelivery(res transport.PushResult) transport.PushResult {
	wsClients := 0
	if d.wsHub != nil {
		wsClients = d.wsHub.Count()
	}
	relayUnknown := res.RelayOK && res.RelaySubscribers == nil
	relayOthers := 0
	if res.RelaySubscribers != nil {
		relayOthers = *res.RelaySubscribers
		if d.connected.Load() && relayOthers > 0 {
			relayOthers--
		}
	}
	directPeers := res.DirectOK
	if relayUnknown && wsClients == 0 && directPeers == 0 {
		res.DeliveredCount = -1
		res.Queued = false
		return res
	}
	bestPeer := directPeers
	if relayOthers > bestPeer {
		bestPeer = relayOthers
	}
	res.DeliveredCount = wsClients + bestPeer
	res.Queued = res.DeliveredCount == 0
	return res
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
		// In LAN-only mode (Relay disabled), if our local Direct HTTP server is up,
		// the encrypted payload is already stored in d.latestEnvelope for LAN/mobile
		// peers (e.g. iOS) to pull even when no direct desktop push targets exist.
		if cfg.RelayURL == "" && d.DirectAddr() != "" {
			res = transport.PushResult{Route: "direct"}
			err = nil
		} else {
			return res, err
		}
	}
	res = d.finalizePushDelivery(res)
	nowUnix := time.Now().UTC().Unix()
	d.mu.Lock()
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = cfg.DeviceName
	d.lastRoute = res.Route
	envForHist := env
	d.recordRecentLocked(RecentPayload{
		ID:        env.ID,
		Text:      text,
		Sender:    cfg.DeviceName,
		Direction: "sent",
		Route:     res.Route,
		Queued:    res.Queued,
		TS:        nowUnix,
	}, &envForHist)
	d.mu.Unlock()
	d.wsHub.BroadcastEnvelope(env)
	d.emit(Event{
		Type:           "clipboard_sent",
		Sender:         cfg.DeviceName,
		Route:          res.Route,
		DeliveredCount: res.DeliveredCount,
		Queued:         res.Queued,
	})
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
	if payload.Op != "" {
		return nil, route, nil
	}
	if payload.BatchID != "" && !crypto.ValidBlobID(payload.BatchID) {
		return nil, route, errors.New("invalid batch_id")
	}
	if payload.IsLANBlob() && !crypto.ValidBlobID(payload.BlobID) {
		return nil, route, errors.New("invalid blob_id")
	}
	payload.Thumbnail = sanitizeThumbnailBase64(payload.Thumbnail)
	nowUnix := time.Now().UTC().Unix()
	kind := payload.EffectiveKind()
	if kind == crypto.KindImage || kind == crypto.KindFile {
		if payload.IsLANBlob() {
			d.mu.Lock()
			d.lastSyncUnix = nowUnix
			d.lastSyncSender = payload.Sender
			d.lastRoute = route
			d.recordRecentLocked(d.recentFromLANBlobLocked(env.ID, payload, route, nowUnix), env)
			d.mu.Unlock()
			d.emit(Event{Type: "clipboard_received", Sender: payload.Sender, Route: route})
			return &payload, route, nil
		}
		savedPath, byteSize, width, height, err := d.applyIncomingMedia(payload, env.ID, true)
		if err != nil {
			return nil, route, err
		}
		d.mu.Lock()
		d.lastSyncUnix = nowUnix
		d.lastSyncSender = payload.Sender
		d.lastRoute = route
		d.recordRecentLocked(RecentPayload{
			ID:        env.ID,
			Kind:      kind,
			Mime:      payload.Mime,
			Filename:  payload.Filename,
			ByteSize:  byteSize,
			Width:     width,
			Height:    height,
			SavedPath: savedPath,
			Sender:    payload.Sender,
			Direction: "received",
			Route:     route,
			TS:        nowUnix,
		}, env)
		d.mu.Unlock()
		d.emit(Event{Type: "clipboard_received", Sender: payload.Sender, Route: route})
		return &payload, route, nil
	}
	if len(payload.Text) > crypto.MaxTextBytes {
		return nil, route, errors.New("decrypted text exceeds 64 KiB cap")
	}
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
	}, env)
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
			"device_name": func() string {
				if cfg != nil {
					return cfg.DeviceName
				}
				return ""
			}(),
		})
	})
	mux.HandleFunc("POST /hello", func(w http.ResponseWriter, r *http.Request) {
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
		payload, err := crypto.DecryptEnvelope(encKey, chID, env)
		if err != nil {
			http.Error(w, err.Error(), http.StatusForbidden)
			return
		}
		if env.SenderID != cfg.SenderID && d.markSeen("hello:"+envelopeDigest(env)) {
			nowUnix := time.Now().UTC().Unix()
			d.mu.Lock()
			isNew := d.recordPeerLocked(env.SenderID, payload.Sender, "direct", nowUnix)
			d.mu.Unlock()
			if isNew {
				d.emit(Event{Type: "peer_connected", Sender: payload.Sender, Route: "direct"})
			} else {
				d.emit(Event{Type: "status_changed"})
			}
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"ok":          true,
			"device_name": cfg.DeviceName,
			"sender_id":   cfg.SenderID,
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
	mux.HandleFunc("GET /history", func(w http.ResponseWriter, r *http.Request) {
		d.mu.Lock()
		items := make([]crypto.WireEnvelope, len(d.historyEnvelopes))
		copy(items, d.historyEnvelopes)
		d.mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"items": items})
	})
	mux.HandleFunc("GET /blobs/{blob_id}", d.handleDirectBlobGet)
	mux.HandleFunc("POST /blobs/{blob_id}", d.handleDirectBlobPost)
	mux.HandleFunc("GET /ws", d.handleDirectWS)
	return mux
}

func (d *Daemon) watchClipboard(ctx context.Context) {
	changed := newChangeGate(d.clip)
	if initial, err := d.clip.Read(); err == nil && initial != "" {
		d.mu.Lock()
		d.lastClipHash = clipboard.HashText(initial)
		d.mu.Unlock()
	} else if imgClip, ok := d.clip.(clipboard.ImageProvider); ok {
		if raw, mime, err := imgClip.ReadImage(); err == nil && len(raw) > 0 {
			d.mu.Lock()
			d.recordLastImageHashLocked(raw, mime)
			d.mu.Unlock()
		}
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
			cfg, _, _, _ := d.currentConfig()
			if cfg == nil || !cfg.AutoBroadcast || d.paused.Load() || !changed() {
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
					continue
				}
			}
			lastWasConcealed = false
			if text == "" {
				if imgClip, ok := d.clip.(clipboard.ImageProvider); ok {
					if raw, mime, imgErr := imgClip.ReadImage(); imgErr == nil && len(raw) > 0 {
						imgHash := clipboard.HashBytes(raw)
						d.mu.Lock()
						sameImg := d.isLastImageHashLocked(imgHash)
						d.mu.Unlock()
						if sameImg {
							continue
						}
						prepared, outMime, w, h, prepErr := PrepareImageForSend(raw, mime)
						if prepErr != nil {
							if errors.Is(prepErr, errImageTooLarge) && imgHash != lastSkippedHash {
								lastSkippedHash = imgHash
								d.emit(Event{Type: "payload_skipped", Reason: "too_large", Size: len(raw)})
							}
							continue
						}
						lastSkippedHash = ""
						d.mu.Lock()
						d.recordLastImageHashLocked(raw, mime)
						d.mu.Unlock()
						_, _ = d.PushImage(ctx, prepared, outMime, "", w, h)
						continue
					}
				}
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
	if d.wsHub != nil {
		d.wsHub.CloseAll()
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
	d.directError = ""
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
		listenAddr = config.DefaultListenAddr
	}
	var boundAddr net.Addr
	directLn, err := net.Listen("tcp", listenAddr)
	if err != nil {
		// Keep daemon and Unix socket alive so desktop UI can surface the port conflict
		// and let the user change the port in Settings.
		d.mu.Lock()
		d.directAddr = ""
		d.directError = fmt.Sprintf("direct listener failed on %s: %v", listenAddr, err)
		d.mu.Unlock()
	} else {
		boundAddr = directLn.Addr()
		d.mu.Lock()
		d.directAddr = boundAddr.String()
		d.directError = ""
		d.mu.Unlock()

		directSrv := &http.Server{
			Handler:           d.directMux(),
			ReadHeaderTimeout: 5 * time.Second,
			IdleTimeout:       30 * time.Second,
		}
		d.directSrv = directSrv
		go func() { _ = directSrv.Serve(directLn) }()
		if warn := checkDirectFirewallWarning(boundAddr.String()); warn != "" {
			fmt.Fprintf(os.Stderr, "[warn] %s\n", warn)
		}
	}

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
			if ok {
				go func() { _, _ = d.SyncHistory(syncCtx) }()
			}
		})
	}
	go d.watchClipboard(syncCtx)
	if boundAddr != nil {
		mdnsDone := make(chan struct{})
		d.mdnsDone = mdnsDone
		go func() {
			defer close(mdnsDone)
			d.runMDNSLoop(syncCtx, boundAddr, cfg.DeviceName, cfg.SenderID)
		}()
	}
	return nil
}

func (d *Daemon) restartSyncLoops() error {
	d.syncMu.Lock()
	defer d.syncMu.Unlock()
	d.stopSyncLoopsLocked()
	return d.startSyncLoopsLocked()
}

func (d *Daemon) Run(ctx context.Context) error {
	var (
		sockLock *os.File
		sockLn   net.Listener
		sockSrv  *http.Server
	)
	if d.socketPath != "" {
		if err := os.MkdirAll(filepath.Dir(d.socketPath), 0o700); err != nil {
			return err
		}
		var err error
		sockLock, err = acquireSocketLock(d.socketPath)
		if err != nil {
			return err
		}
		defer releaseSocketLock(sockLock)

		if probe, err := net.DialTimeout("unix", d.socketPath, 300*time.Millisecond); err == nil {
			_ = probe.Close()
			return fmt.Errorf("another airclipboard daemon is already running at %s", d.socketPath)
		}
		_ = os.Remove(d.socketPath)
		sockLn, err = net.Listen("unix", d.socketPath)
		if err != nil {
			return fmt.Errorf("unix socket failed at %s: %w", d.socketPath, err)
		}
		if err := os.Chmod(d.socketPath, 0o600); err != nil {
			_ = sockLn.Close()
			_ = os.Remove(d.socketPath)
			return fmt.Errorf("chmod unix socket %s: %w", d.socketPath, err)
		}
	}

	d.syncMu.Lock()
	d.runCtx = ctx
	err := d.startSyncLoopsLocked()
	d.syncMu.Unlock()
	if err != nil {
		if sockLn != nil {
			_ = sockLn.Close()
			_ = os.Remove(d.socketPath)
		}
		return err
	}

	if sockLn != nil {
		sockSrv = &http.Server{
			Handler:           d.socketMux(ctx),
			ReadHeaderTimeout: 5 * time.Second,
			IdleTimeout:       60 * time.Second,
		}
		go func() { _ = sockSrv.Serve(sockLn) }()
	}

	<-ctx.Done()
	d.syncMu.Lock()
	d.stopSyncLoopsLocked()
	d.syncMu.Unlock()
	d.mu.Lock()
	for _, item := range d.recent {
		d.removeMediaCacheFileLocked(item.SavedPath)
	}
	d.mu.Unlock()
	if sockSrv != nil {
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		_ = sockSrv.Shutdown(shutdownCtx)
		_ = os.Remove(d.socketPath)
	}
	return nil
}
