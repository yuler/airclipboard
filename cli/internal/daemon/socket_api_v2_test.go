package daemon

import (
	"bufio"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func startTestDaemon(t *testing.T, cfg *config.Config, cfgPath string, clip clipboard.Provider) (*Daemon, string, context.CancelFunc) {
	t.Helper()
	tmpDir, err := os.MkdirTemp("/tmp", "ac-v2-*")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(tmpDir) })
	sockPath := filepath.Join(tmpDir, "d.sock")

	d, err := New(cfg, clip, sockPath)
	if err != nil {
		t.Fatal(err)
	}
	if cfgPath != "" {
		d.SetConfigPath(cfgPath)
	}

	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	runErr := make(chan error, 1)
	go func() { runErr <- d.Run(ctx) }()

	sc := NewSocketClient(sockPath)
	for i := 0; i < 60; i++ {
		select {
		case err := <-runErr:
			t.Fatalf("daemon exited early: %v", err)
		default:
		}
		if _, err := sc.Status(ctx); err == nil {
			return d, sockPath, cancel
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("daemon socket did not become ready")
	return nil, "", nil
}

func TestStatusV2AndUnpairedToPairedToResetLifecycle(t *testing.T) {
	tmpCfgDir := t.TempDir()
	cfgPath := filepath.Join(tmpCfgDir, "config.json")

	// Start mock relay that accepts channel POSTs
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost && strings.HasPrefix(r.URL.Path, "/v1/channels/") {
			w.Header().Set("Content-Type", "application/json")
			_, _ = w.Write([]byte(`{"ok":true,"id":"msg-1"}`))
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer relay.Close()

	memClip := clipboard.NewMemoryProvider("")
	_, sockPath, _ := startTestDaemon(t, nil, cfgPath, memClip)
	sc := NewSocketClient(sockPath)
	ctx := context.Background()

	// 1. Unpaired status
	st, err := sc.Status(ctx)
	if err != nil {
		t.Fatalf("status failed: %v", err)
	}
	if st.APIVersion != 2 {
		t.Fatalf("expected api_version=2, got %d", st.APIVersion)
	}
	if st.DaemonVersion == "" {
		t.Fatal("expected non-empty daemon_version")
	}
	if st.Paired {
		t.Fatal("expected paired=false when started without config")
	}
	if st.Route != "" {
		t.Fatalf("expected empty route when unpaired, got %q", st.Route)
	}

	// Unpaired guards: pairing-uri, reset, push, pull, and guest must fail with 409
	if _, err := sc.PairingURI(ctx); err == nil || !strings.Contains(err.Error(), "409") {
		t.Fatalf("expected 409 for GET /pairing-uri when unpaired, got %v", err)
	}
	if _, err := sc.Reset(ctx); err == nil || !strings.Contains(err.Error(), "409") {
		t.Fatalf("expected 409 for POST /reset when unpaired, got %v", err)
	}
	if _, err := sc.Push(ctx, "blocked"); err == nil || !strings.Contains(err.Error(), "409") {
		t.Fatalf("expected 409 for POST /push when unpaired, got %v", err)
	}
	if _, err := sc.Pull(ctx); err == nil || !strings.Contains(err.Error(), "409") {
		t.Fatalf("expected 409 for POST /pull when unpaired, got %v", err)
	}
	if _, err := sc.CreateGuest(ctx, "write-only", 300, ""); err == nil || !strings.Contains(err.Error(), "409") {
		t.Fatalf("expected 409 for POST /guest when unpaired, got %v", err)
	}

	// 2. POST /init transitions to paired and persists 0600 config
	st, err = sc.Init(ctx, InitRequest{
		RelayURL:   relay.URL,
		DeviceName: "MacBook-Test",
		ListenAddr: "127.0.0.1:0",
	})
	if err != nil {
		t.Fatalf("POST /init failed: %v", err)
	}
	if !st.Paired || st.DeviceName != "MacBook-Test" || st.RelayURL != relay.URL || st.ChannelPrefix == "" {
		t.Fatalf("unexpected status after init: %+v", st)
	}
	if st.DirectAddr == "" {
		t.Fatal("expected direct listener to start after init")
	}
	fi, err := os.Stat(cfgPath)
	if err != nil {
		t.Fatalf("expected config saved at %s: %v", cfgPath, err)
	}
	if fi.Mode().Perm() != 0o600 {
		t.Fatalf("expected config perm 0600, got %o", fi.Mode().Perm())
	}

	// 3. GET /pairing-uri returns valid URI matching persisted secret
	uri1, err := sc.PairingURI(ctx)
	if err != nil {
		t.Fatalf("GET /pairing-uri failed: %v", err)
	}
	parsed1, err := config.ParsePairingURI(uri1)
	if err != nil {
		t.Fatalf("returned invalid pairing URI %q: %v", uri1, err)
	}
	if parsed1.RelayURL != relay.URL {
		t.Fatalf("expected relay URL %q in URI, got %q", relay.URL, parsed1.RelayURL)
	}

	// 4. Push updates status.route to "relay"
	pushRes, err := sc.Push(ctx, "hello v2")
	if err != nil {
		t.Fatalf("POST /push failed: %v", err)
	}
	if pushRes.Route != "relay" {
		t.Fatalf("expected push route 'relay', got %q", pushRes.Route)
	}
	st, err = sc.Status(ctx)
	if err != nil {
		t.Fatalf("status after push failed: %v", err)
	}
	if st.Route != "relay" {
		t.Fatalf("expected status.route='relay' after push, got %q", st.Route)
	}

	// 5. POST /reset generates a new Master Secret and restarts sync loops
	oldPrefix := st.ChannelPrefix
	st, err = sc.Reset(ctx)
	if err != nil {
		t.Fatalf("POST /reset failed: %v", err)
	}
	if !st.Paired || st.ChannelPrefix == "" || st.ChannelPrefix == oldPrefix {
		t.Fatalf("expected new channel prefix after reset, old=%q new=%q", oldPrefix, st.ChannelPrefix)
	}
	uri2, err := sc.PairingURI(ctx)
	if err != nil {
		t.Fatalf("GET /pairing-uri after reset failed: %v", err)
	}
	if uri2 == uri1 {
		t.Fatal("expected different pairing URI after reset")
	}

	// 6. POST /pair with a known URI pairs to that exact Master Secret
	knownSecret, _ := crypto.GenerateMasterSecret()
	targetCfg := &config.Config{
		MasterSecret: knownSecret,
		RelayURL:     relay.URL,
	}
	expectedCh, _, _ := targetCfg.DerivedKeys()
	st, err = sc.Pair(ctx, targetCfg.PairingURI())
	if err != nil {
		t.Fatalf("POST /pair failed: %v", err)
	}
	if !st.Paired || st.ChannelPrefix != expectedCh[:10] {
		t.Fatalf("expected paired to channel prefix %q, got %+v", expectedCh[:10], st)
	}
	// Verify JSON wire format of GET /status has required v2 keys
	rawResp, err := sc.httpClient.Get("http://daemon/status")
	if err != nil {
		t.Fatal(err)
	}
	defer rawResp.Body.Close()
	var m map[string]any
	if err := json.NewDecoder(rawResp.Body).Decode(&m); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"api_version", "daemon_version", "paired", "route"} {
		if _, ok := m[key]; !ok {
			t.Fatalf("GET /status JSON missing key %q: %v", key, m)
		}
	}
}

func TestRecentPayloadsRingAndWriteWithoutRepush(t *testing.T) {
	var pushCount int
	var pushMu = make(chan struct{}, 1)
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost && strings.HasPrefix(r.URL.Path, "/v1/channels/") {
			pushMu <- struct{}{}
			pushCount++
			<-pushMu
			w.Header().Set("Content-Type", "application/json")
			_, _ = w.Write([]byte(`{"ok":true,"id":"ok"}`))
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer relay.Close()

	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     relay.URL,
		DeviceName:   "Desktop-Recent",
		SenderID:     "sender-desktop-recent",
		ListenAddr:   "127.0.0.1:0",
	}
	chID, encKey, _ := cfg.DerivedKeys()

	memClip := clipboard.NewMemoryProvider("")
	d, sockPath, _ := startTestDaemon(t, cfg, "", memClip)
	sc := NewSocketClient(sockPath)
	ctx := context.Background()

	// Empty initially
	items, err := sc.Recent(ctx)
	if err != nil {
		t.Fatalf("GET /recent failed: %v", err)
	}
	if len(items) != 0 {
		t.Fatalf("expected 0 recent items initially, got %d", len(items))
	}

	// Send 4 payloads
	for _, txt := range []string{"sent-1", "sent-2", "sent-3", "sent-4"} {
		if _, err := sc.Push(ctx, txt); err != nil {
			t.Fatalf("push %q failed: %v", txt, err)
		}
	}

	// Receive 2 payloads via direct /push
	directAddr := d.DirectAddr()
	for _, txt := range []string{"recv-1", "recv-2"} {
		env, err := crypto.EncryptEnvelope(encKey, chID, "sender-phone", "iPhone", txt)
		if err != nil {
			t.Fatal(err)
		}
		raw, _ := json.Marshal(env)
		resp, err := http.Post("http://"+directAddr+"/push", "application/json", strings.NewReader(string(raw)))
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			t.Fatalf("direct push %q returned %d", txt, resp.StatusCode)
		}
	}

	items, err = sc.Recent(ctx)
	if err != nil {
		t.Fatalf("GET /recent failed: %v", err)
	}
	if len(items) != 6 {
		t.Fatalf("expected 6 shared history items, got %d", len(items))
	}
	wantTexts := []string{"recv-2", "recv-1", "sent-4", "sent-3", "sent-2", "sent-1"}
	for i, want := range wantTexts {
		if items[i].Text != want {
			t.Fatalf("recent[%d].Text = %q, want %q", i, items[i].Text, want)
		}
		if items[i].ID == "" || items[i].TS == 0 {
			t.Fatalf("recent[%d] missing id or ts: %+v", i, items[i])
		}
	}
	if items[0].Direction != "received" || items[0].Sender != "iPhone" || items[0].Route != "direct" {
		t.Fatalf("unexpected received item metadata: %+v", items[0])
	}
	if items[2].Direction != "sent" || items[2].Sender != "Desktop-Recent" || items[2].Route != "relay" {
		t.Fatalf("unexpected sent item metadata: %+v", items[2])
	}

	// Write sent-2 back to clipboard without triggering a re-push
	pushMu <- struct{}{}
	beforeWrites := pushCount
	<-pushMu

	targetID := items[4].ID
	if err := sc.WriteRecent(ctx, targetID); err != nil {
		t.Fatalf("POST /recent/%s/write failed: %v", targetID, err)
	}
	gotClip, _ := memClip.Read()
	if gotClip != "sent-2" {
		t.Fatalf("expected clipboard 'sent-2', got %q", gotClip)
	}

	// Wait past one 500ms watcher tick to confirm no re-push happened
	time.Sleep(700 * time.Millisecond)
	pushMu <- struct{}{}
	afterWrites := pushCount
	<-pushMu
	if afterWrites != beforeWrites {
		t.Fatalf("expected no re-push after WriteRecent, push count went from %d to %d", beforeWrites, afterWrites)
	}

	// Unknown ID returns 404
	if err := sc.WriteRecent(ctx, "does-not-exist"); err == nil || !strings.Contains(err.Error(), "404") {
		t.Fatalf("expected 404 for unknown recent id, got %v", err)
	}

	// Reset clears recent payloads
	if _, err := sc.Reset(ctx); err != nil {
		t.Fatalf("reset failed: %v", err)
	}
	items, err = sc.Recent(ctx)
	if err != nil {
		t.Fatalf("GET /recent after reset failed: %v", err)
	}
	if len(items) != 0 {
		t.Fatalf("expected recent cleared after reset, got %d", len(items))
	}
}

type fakeSkipClipboard struct {
	mu   sync.Mutex
	text string
	err  error
}

func (f *fakeSkipClipboard) Set(text string, err error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.text = text
	f.err = err
}

func (f *fakeSkipClipboard) Read() (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.text, f.err
}

func (f *fakeSkipClipboard) Write(text string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.text = text
	f.err = nil
	return nil
}

func TestPayloadSkippedSSEEvents(t *testing.T) {
	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret:  secret,
		DeviceName:    "Desktop-Skip",
		SenderID:      "sender-skip",
		ListenAddr:    "127.0.0.1:0",
		AutoBroadcast: true,
	}
	clip := &fakeSkipClipboard{}
	_, sockPath, _ := startTestDaemon(t, cfg, "", clip)
	sc := NewSocketClient(sockPath)

	sseCtx, sseCancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer sseCancel()

	req, err := http.NewRequestWithContext(sseCtx, http.MethodGet, "http://daemon/events", nil)
	if err != nil {
		t.Fatal(err)
	}
	sseClient := &http.Client{Transport: sc.httpClient.Transport}
	resp, err := sseClient.Do(req)
	if err != nil {
		t.Fatalf("GET /events failed: %v", err)
	}
	defer resp.Body.Close()

	events := make(chan Event, 16)
	go func() {
		scanner := bufio.NewScanner(resp.Body)
		for scanner.Scan() {
			line := scanner.Text()
			if strings.HasPrefix(line, "data: ") {
				var ev Event
				if err := json.Unmarshal([]byte(strings.TrimPrefix(line, "data: ")), &ev); err == nil {
					events <- ev
				}
			}
		}
	}()

	// 1. Trigger oversize skip (> 64 KiB)
	oversize := strings.Repeat("a", crypto.MaxTextBytes+123)
	clip.Set(oversize, nil)

	waitForSkip := func(wantReason string) Event {
		t.Helper()
		deadline := time.After(2 * time.Second)
		for {
			select {
			case ev := <-events:
				if ev.Type == "payload_skipped" && ev.Reason == wantReason {
					return ev
				}
			case <-deadline:
				t.Fatalf("timed out waiting for payload_skipped reason=%q", wantReason)
			}
		}
	}

	evLarge := waitForSkip("too_large")
	if evLarge.Size != len(oversize) {
		t.Fatalf("expected size=%d, got %d", len(oversize), evLarge.Size)
	}

	// 2. Trigger concealed skip
	clip.Set("", clipboard.ErrConcealed)
	evConcealed := waitForSkip("concealed")
	if evConcealed.Size != 0 {
		t.Fatalf("expected size=0 for concealed, got %d", evConcealed.Size)
	}
}

func TestGuestListAndCloseEndpoints(t *testing.T) {
	upgrader := websocket.Upgrader{CheckOrigin: func(r *http.Request) bool { return true }}
	guestWSOpened := make(chan string, 4)
	guestWSCanceled := make(chan string, 4)
	relayDeletes := make(chan string, 4) // "<channel_id>|<owner token header>"
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodDelete && strings.HasPrefix(r.URL.Path, "/v1/guest/") {
			relayDeletes <- strings.TrimPrefix(r.URL.Path, "/v1/guest/") + "|" + r.Header.Get("X-Airclipboard-Owner-Token")
			w.WriteHeader(http.StatusNoContent)
			return
		}
		if r.Method == http.MethodPost && r.URL.Path == "/v1/guest" {
			var req struct {
				ChannelID  string `json:"channel_id"`
				Mode       string `json:"mode"`
				TTLSeconds int    `json:"ttl_seconds"`
			}
			_ = json.NewDecoder(r.Body).Decode(&req)
			w.WriteHeader(http.StatusCreated)
			_ = json.NewEncoder(w).Encode(map[string]any{
				"ok":          true,
				"channel_id":  req.ChannelID,
				"mode":        req.Mode,
				"expires_at":  time.Now().UTC().Unix() + int64(req.TTLSeconds),
				"owner_token": "owner-tok-" + req.ChannelID,
			})
			return
		}
		if strings.HasSuffix(r.URL.Path, "/ws") {
			conn, err := upgrader.Upgrade(w, r, nil)
			if err != nil {
				return
			}
			defer conn.Close()
			select {
			case guestWSOpened <- r.URL.Path:
			default:
			}
			for {
				if _, _, err := conn.ReadMessage(); err != nil {
					break
				}
			}
			select {
			case guestWSCanceled <- r.URL.Path:
			default:
			}
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	t.Cleanup(relay.Close)

	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     relay.URL,
		DeviceName:   "Desktop-Guest",
		SenderID:     "sender-guest",
		ListenAddr:   "127.0.0.1:0",
	}
	_, sockPath, cancelDaemon := startTestDaemon(t, cfg, "", clipboard.NewMemoryProvider("share me"))
	defer cancelDaemon()
	sc := NewSocketClient(sockPath)
	ctx := context.Background()

	// Verify status.route becomes "relay_connected" once main WS connects before any sync
	var gotRelayConnected bool
	for i := 0; i < 40; i++ {
		if st, err := sc.Status(ctx); err == nil && st.Connected && st.Route == "relay_connected" {
			gotRelayConnected = true
			break
		}
		time.Sleep(25 * time.Millisecond)
	}
	if !gotRelayConnected {
		st, _ := sc.Status(ctx)
		t.Fatalf("expected connected=true and route='relay_connected' before any sync, got %+v", st)
	}

	// Empty initially
	guests, err := sc.ListGuests(ctx)
	if err != nil {
		t.Fatalf("GET /guest failed: %v", err)
	}
	if len(guests) != 0 {
		t.Fatalf("expected 0 guests initially, got %d", len(guests))
	}

	// Create write-only guest
	g1, err := sc.CreateGuest(ctx, "write-only", 300, "")
	if err != nil {
		t.Fatalf("POST /guest write-only failed: %v", err)
	}
	if g1.ChannelID == "" || g1.ExpiresAt == 0 {
		t.Fatalf("unexpected guest result: %+v", g1)
	}

	// Wait for guest WS to connect
	wantPath := "/v1/channels/" + g1.ChannelID + "/ws"
	openDeadline := time.After(2 * time.Second)
	for {
		select {
		case p := <-guestWSOpened:
			if p == wantPath {
				goto opened
			}
		case <-openDeadline:
			t.Fatalf("timed out waiting for guest WS %s to open", wantPath)
		}
	}
opened:

	// List returns the active guest with expires_at
	guests, err = sc.ListGuests(ctx)
	if err != nil {
		t.Fatalf("GET /guest failed: %v", err)
	}
	if len(guests) != 1 || guests[0].ChannelID != g1.ChannelID || guests[0].ExpiresAt != g1.ExpiresAt {
		t.Fatalf("unexpected guest list: %+v", guests)
	}

	// The owner token is never exposed over the socket.
	raw, _ := json.Marshal(guests)
	if strings.Contains(string(raw), "owner") {
		t.Fatalf("GET /guest leaked owner token: %s", raw)
	}

	// DELETE /guest/{channel_id} Closes on the relay, cancels listener and removes session
	if err := sc.CloseGuest(ctx, g1.ChannelID); err != nil {
		t.Fatalf("DELETE /guest/%s failed: %v", g1.ChannelID, err)
	}
	select {
	case got := <-relayDeletes:
		if want := g1.ChannelID + "|owner-tok-" + g1.ChannelID; got != want {
			t.Fatalf("relay DELETE = %q, want %q", got, want)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("relay never received DELETE /v1/guest/{id}")
	}
	// Confirm the guest WS listener was canceled
	cancelDeadline := time.After(2 * time.Second)
	for {
		select {
		case p := <-guestWSCanceled:
			if p == wantPath {
				goto canceled
			}
		case <-cancelDeadline:
			t.Fatalf("timed out waiting for guest WS %s cancellation", wantPath)
		}
	}
canceled:
	guests, err = sc.ListGuests(ctx)
	if err != nil {
		t.Fatalf("GET /guest after delete failed: %v", err)
	}
	if len(guests) != 0 {
		t.Fatalf("expected 0 guests after delete, got %d", len(guests))
	}

	// Deleting again returns 404
	if err := sc.CloseGuest(ctx, g1.ChannelID); err == nil || !strings.Contains(err.Error(), "404") {
		t.Fatalf("expected 404 on second delete, got %v", err)
	}
}

func TestUnpairedDirectPairAndPullEndpoint(t *testing.T) {
	secret, _ := crypto.GenerateMasterSecret()
	tmpCfg := &config.Config{MasterSecret: secret}
	chID, encKey, _ := tmpCfg.DerivedKeys()
	env, err := crypto.EncryptEnvelope(encKey, chID, "sender-other", "iPad", "pulled from relay")
	if err != nil {
		t.Fatal(err)
	}

	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodGet && r.URL.Path == "/v1/channels/"+chID {
			w.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(w).Encode(env)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	t.Cleanup(relay.Close)

	tmpCfg.RelayURL = relay.URL
	memClip := clipboard.NewMemoryProvider("")
	_, sockPath, cancelDaemon := startTestDaemon(t, nil, filepath.Join(t.TempDir(), "config.json"), memClip)
	defer cancelDaemon()
	sc := NewSocketClient(sockPath)
	ctx := context.Background()

	// Pair directly from unpaired state
	st, err := sc.Pair(ctx, tmpCfg.PairingURI())
	if err != nil {
		t.Fatalf("POST /pair from unpaired failed: %v", err)
	}
	if !st.Paired || st.ChannelPrefix != chID[:10] {
		t.Fatalf("unexpected status after pair: %+v", st)
	}

	// POST /pull decrypts payload, writes clipboard, records recent, and updates status.route
	pulled, err := sc.Pull(ctx)
	if err != nil {
		t.Fatalf("POST /pull failed: %v", err)
	}
	if pulled == nil || pulled.Payload == nil || pulled.Payload.Text != "pulled from relay" || pulled.Route != "relay" {
		t.Fatalf("unexpected pull result: %+v", pulled)
	}
	if got, _ := memClip.Read(); got != "pulled from relay" {
		t.Fatalf("expected clipboard 'pulled from relay', got %q", got)
	}
	st, _ = sc.Status(ctx)
	if st.Route != "relay" {
		t.Fatalf("expected status.route='relay' after pull, got %q", st.Route)
	}
	recent, _ := sc.Recent(ctx)
	if len(recent) != 1 || recent[0].Text != "pulled from relay" || recent[0].Direction != "received" {
		t.Fatalf("expected pulled payload in recent, got %+v", recent)
	}
}

func TestCloseGuestRelayErrors(t *testing.T) {
	status := http.StatusNotFound
	var deletes int
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost && r.URL.Path == "/v1/guest" {
			var req struct {
				ChannelID string `json:"channel_id"`
			}
			_ = json.NewDecoder(r.Body).Decode(&req)
			w.WriteHeader(http.StatusCreated)
			_ = json.NewEncoder(w).Encode(map[string]any{
				"ok": true, "channel_id": req.ChannelID, "mode": "read-once",
				"expires_at": time.Now().UTC().Unix() + 300, "owner_token": "tok",
			})
			return
		}
		if r.Method == http.MethodDelete {
			deletes++
			w.WriteHeader(status)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	t.Cleanup(relay.Close)

	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{MasterSecret: secret, RelayURL: relay.URL, DeviceName: "D", SenderID: "s", ListenAddr: "127.0.0.1:0"}
	_, sockPath, cancelDaemon := startTestDaemon(t, cfg, "", clipboard.NewMemoryProvider("x"))
	defer cancelDaemon()
	sc := NewSocketClient(sockPath)
	ctx := context.Background()

	g, err := sc.CreateGuest(ctx, "read-once", 300, "secret text")
	if err != nil {
		t.Fatal(err)
	}

	// Relay failure (e.g. 500): Close fails and the session stays so it can be retried.
	status = http.StatusInternalServerError
	if err := sc.CloseGuest(ctx, g.ChannelID); err == nil {
		t.Fatal("expected error when relay DELETE fails")
	}
	if gs, _ := sc.ListGuests(ctx); len(gs) != 1 {
		t.Fatalf("session should remain after failed close, got %d", len(gs))
	}

	// Relay 404 (already Expired/Burned/Closed) counts as success.
	status = http.StatusNotFound
	if err := sc.CloseGuest(ctx, g.ChannelID); err != nil {
		t.Fatalf("relay 404 should be success, got %v", err)
	}
	if gs, _ := sc.ListGuests(ctx); len(gs) != 0 {
		t.Fatalf("expected 0 sessions, got %d", len(gs))
	}
	if deletes != 2 {
		t.Fatalf("expected 2 relay DELETEs, got %d", deletes)
	}
}
