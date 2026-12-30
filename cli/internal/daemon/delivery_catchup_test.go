package daemon

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestPushTextDeliveryCountsAndQueuedFlag(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}

	var responseBody string
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(responseBody))
	}))
	defer relay.Close()

	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     relay.URL,
		DeviceName:   "Linux-PC",
		SenderID:     "sender-linux",
	}
	d, err := New(cfg, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatal(err)
	}
	d.connected.Store(true)

	// Case 1: Only self subscribed on Relay (subscribers == 1) -> 0 other devices -> queued.
	responseBody = `{"ok":true,"id":"m1","subscribers":1}`
	res, err := d.PushText(context.Background(), "hello queued")
	if err != nil {
		t.Fatalf("PushText queued failed: %v", err)
	}
	if res.DeliveredCount != 0 || !res.Queued {
		t.Fatalf("expected DeliveredCount=0 Queued=true, got %+v", res)
	}
	recent := d.Recent()
	if len(recent) != 1 || !recent[0].Queued {
		t.Fatalf("expected recent item Queued=true, got %+v", recent)
	}

	// Case 2: Self + 1 other device on Relay (subscribers == 2) -> DeliveredCount == 1, Queued == false.
	responseBody = `{"ok":true,"id":"m2","subscribers":2}`
	res, err = d.PushText(context.Background(), "hello delivered")
	if err != nil {
		t.Fatalf("PushText delivered failed: %v", err)
	}
	if res.DeliveredCount != 1 || res.Queued {
		t.Fatalf("expected DeliveredCount=1 Queued=false, got %+v", res)
	}
	recent = d.Recent()
	if len(recent) < 1 || recent[0].Queued {
		t.Fatalf("expected newest recent item Queued=false, got %+v", recent[0])
	}

	// Case 3: Older Relay omitting subscribers field -> unknown (-1), Queued == false.
	responseBody = `{"ok":true,"id":"m3"}`
	res, err = d.PushText(context.Background(), "hello legacy relay")
	if err != nil {
		t.Fatalf("PushText legacy relay failed: %v", err)
	}
	if res.DeliveredCount != -1 || res.Queued {
		t.Fatalf("expected DeliveredCount=-1 Queued=false, got %+v", res)
	}
}

func TestSyncHistoryCatchupAutoWriteWindow(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}

	var historyItems []crypto.WireEnvelope
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"items": historyItems})
	}))
	defer relay.Close()

	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     relay.URL,
		DeviceName:   "Linux-PC",
		SenderID:     "sender-linux",
	}
	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		t.Fatal(err)
	}

	memClip := clipboard.NewMemoryProvider("initial-local")
	d, err := New(cfg, memClip, "")
	if err != nil {
		t.Fatal(err)
	}

	// Stale item (10 minutes old): merges into history, must NOT overwrite clipboard.
	staleTS := time.Now().Add(-10 * time.Minute).UTC().Unix()
	staleEnv, err := crypto.EncryptPayload(encKey, chID, "sender-ios", crypto.PlaintextPayload{
		Text:   "stale message",
		Sender: "iPhone",
		TS:     staleTS,
	})
	if err != nil {
		t.Fatal(err)
	}
	historyItems = []crypto.WireEnvelope{staleEnv}

	merged, err := d.SyncHistory(context.Background())
	if err != nil || merged != 1 {
		t.Fatalf("SyncHistory stale failed: merged=%d err=%v", merged, err)
	}
	if got, _ := memClip.Read(); got != "initial-local" {
		t.Fatalf("stale item should not overwrite clipboard, got %q", got)
	}

	// Fresh item (1 minute old): merges into history AND auto-writes clipboard.
	freshTS := time.Now().Add(-1 * time.Minute).UTC().Unix()
	freshEnv, err := crypto.EncryptPayload(encKey, chID, "sender-ios", crypto.PlaintextPayload{
		Text:   "fresh catchup message",
		Sender: "iPhone",
		TS:     freshTS,
	})
	if err != nil {
		t.Fatal(err)
	}
	historyItems = []crypto.WireEnvelope{freshEnv, staleEnv}

	merged, err = d.SyncHistory(context.Background())
	if err != nil || merged != 2 {
		t.Fatalf("SyncHistory fresh failed: merged=%d err=%v", merged, err)
	}
	if got, _ := memClip.Read(); got != "fresh catchup message" {
		t.Fatalf("fresh item should overwrite clipboard, got %q", got)
	}

	// Re-running SyncHistory with the same fresh item must NOT overwrite local clipboard again.
	_ = memClip.Write("local-after-catchup")
	if _, err := d.SyncHistory(context.Background()); err != nil {
		t.Fatalf("second SyncHistory failed: %v", err)
	}
	if got, _ := memClip.Read(); got != "local-after-catchup" {
		t.Fatalf("already-seen item should not overwrite clipboard again, got %q", got)
	}
}

func TestSyncHistoryKeepsQueuedFlagOnSentItems(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}

	var historyItems []crypto.WireEnvelope
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if r.Method == http.MethodGet {
			_ = json.NewEncoder(w).Encode(map[string]any{"items": historyItems})
			return
		}
		_, _ = w.Write([]byte(`{"ok":true,"id":"m1","subscribers":1}`))
	}))
	defer relay.Close()

	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     relay.URL,
		DeviceName:   "Linux-PC",
		SenderID:     "sender-linux",
	}
	d, err := New(cfg, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatal(err)
	}
	d.connected.Store(true)

	res, err := d.PushText(context.Background(), "queued while alone")
	if err != nil {
		t.Fatal(err)
	}
	if !res.Queued {
		t.Fatalf("expected push to be queued, got %+v", res)
	}
	d.mu.Lock()
	envs := append([]crypto.WireEnvelope(nil), d.historyEnvelopes...)
	d.mu.Unlock()
	if len(envs) != 1 {
		t.Fatalf("expected 1 cached envelope, got %d", len(envs))
	}
	historyItems = envs

	// Reconnect catch-up re-merges our own sent item from Relay history.
	if _, err := d.SyncHistory(context.Background()); err != nil {
		t.Fatal(err)
	}
	recent := d.Recent()
	if len(recent) != 1 || recent[0].Direction != "sent" || !recent[0].Queued {
		t.Fatalf("expected sent item to keep Queued=true after SyncHistory, got %+v", recent)
	}
}
