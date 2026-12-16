package daemon

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func waitForDirectAddr(t *testing.T, d *Daemon) string {
	t.Helper()
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		if addr := d.DirectAddr(); addr != "" {
			return addr
		}
		time.Sleep(15 * time.Millisecond)
	}
	t.Fatal("daemon direct listener did not start")
	return ""
}

func waitForWSCount(t *testing.T, d *Daemon, want int) {
	t.Helper()
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		if d.wsHub.Count() == want {
			return
		}
		time.Sleep(15 * time.Millisecond)
	}
	t.Fatalf("expected wsHub count %d, got %d", want, d.wsHub.Count())
}

func TestDirectWSRejectsUnauthorized(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "Desktop-WS-Auth",
		SenderID:     "sender-ws-auth",
		ListenAddr:   "127.0.0.1:0",
	}
	d, _, cancel := startTestDaemon(t, cfg, "", clipboard.NewMemoryProvider(""))
	defer cancel()

	addr := waitForDirectAddr(t, d)
	wsURL := "ws://" + addr + "/ws"

	// Missing channel header
	_, resp, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err == nil {
		t.Fatal("expected dial without channel header to fail")
	}
	if resp == nil || resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 Unauthorized, got resp=%v err=%v", resp, err)
	}

	// Wrong channel header
	_, resp, err = websocket.DefaultDialer.Dial(wsURL, http.Header{
		"X-Airclipboard-Channel": []string{"wrong-channel-id"},
	})
	if err == nil {
		t.Fatal("expected dial with wrong channel header to fail")
	}
	if resp == nil || resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 Unauthorized for wrong channel, got resp=%v err=%v", resp, err)
	}
}

func TestDirectWSReceivesPushIncomingAndDelete(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "Desktop-WS",
		SenderID:     "sender-ws-desktop",
		ListenAddr:   "127.0.0.1:0",
	}
	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		t.Fatal(err)
	}

	d, _, cancel := startTestDaemon(t, cfg, "", clipboard.NewMemoryProvider(""))
	defer cancel()

	addr := waitForDirectAddr(t, d)
	conn, _, err := websocket.DefaultDialer.Dial("ws://"+addr+"/ws", http.Header{
		"X-Airclipboard-Channel": []string{chID},
	})
	if err != nil {
		t.Fatalf("authorized WS dial failed: %v", err)
	}
	defer conn.Close()
	waitForWSCount(t, d, 1)

	readEnvelope := func() (crypto.WireEnvelope, crypto.PlaintextPayload) {
		t.Helper()
		_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
		mt, data, err := conn.ReadMessage()
		if err != nil {
			t.Fatalf("ReadMessage failed: %v", err)
		}
		if mt != websocket.TextMessage {
			t.Fatalf("expected text frame, got %d", mt)
		}
		var env crypto.WireEnvelope
		if err := json.Unmarshal(data, &env); err != nil {
			t.Fatalf("unmarshal envelope failed: %v", err)
		}
		payload, err := crypto.DecryptEnvelope(encKey, chID, env)
		if err != nil {
			t.Fatalf("decrypt envelope failed: %v", err)
		}
		return env, payload
	}

	// 1. Local PushText fans out immediately over /ws.
	if _, err := d.PushText(context.Background(), "hello over lan ws"); err != nil {
		t.Fatalf("PushText failed: %v", err)
	}
	pushedEnv, pushedPayload := readEnvelope()
	if pushedPayload.Text != "hello over lan ws" || pushedPayload.Sender != "Desktop-WS" {
		t.Fatalf("unexpected pushed payload: %+v", pushedPayload)
	}

	// 2. Remote incoming /push fans out over /ws.
	remoteEnv, err := crypto.EncryptEnvelope(encKey, chID, "sender-other", "Laptop", "from laptop")
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := json.Marshal(remoteEnv)
	resp, err := http.Post("http://"+addr+"/push", "application/json", bytes.NewReader(raw))
	if err != nil {
		t.Fatalf("POST /push failed: %v", err)
	}
	resp.Body.Close()

	gotEnv, gotPayload := readEnvelope()
	if gotEnv.ID != remoteEnv.ID || gotPayload.Text != "from laptop" {
		t.Fatalf("unexpected remote payload: id=%s payload=%+v", gotEnv.ID, gotPayload)
	}

	// 3. DeleteRecent broadcasts delete tombstone over /ws.
	if err := d.DeleteRecent(context.Background(), pushedEnv.ID); err != nil {
		t.Fatalf("DeleteRecent failed: %v", err)
	}
	_, delPayload := readEnvelope()
	if delPayload.Op != crypto.OpDelete || delPayload.TargetID != pushedEnv.ID {
		t.Fatalf("expected delete tombstone for %s, got %+v", pushedEnv.ID, delPayload)
	}
}

func TestDirectWSCleanDisconnectAndShutdown(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "Desktop-WS-Close",
		SenderID:     "sender-ws-close",
		ListenAddr:   "127.0.0.1:0",
	}
	chID, _, err := cfg.DerivedKeys()
	if err != nil {
		t.Fatal(err)
	}

	d, _, cancel := startTestDaemon(t, cfg, "", clipboard.NewMemoryProvider(""))
	addr := waitForDirectAddr(t, d)
	headers := http.Header{"X-Airclipboard-Channel": []string{chID}}

	// Client-initiated close cleans up hub entry.
	c1, _, err := websocket.DefaultDialer.Dial("ws://"+addr+"/ws", headers)
	if err != nil {
		t.Fatalf("dial c1 failed: %v", err)
	}
	waitForWSCount(t, d, 1)
	_ = c1.Close()
	waitForWSCount(t, d, 0)

	// Daemon shutdown closes active WS clients promptly.
	c2, _, err := websocket.DefaultDialer.Dial("ws://"+addr+"/ws", headers)
	if err != nil {
		t.Fatalf("dial c2 failed: %v", err)
	}
	defer c2.Close()
	waitForWSCount(t, d, 1)

	cancel()

	_ = c2.SetReadDeadline(time.Now().Add(2 * time.Second))
	if _, _, err := c2.ReadMessage(); err == nil {
		t.Fatal("expected c2 ReadMessage to fail on daemon shutdown")
	}
	waitForWSCount(t, d, 0)
}
