package daemon

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestWriteOnlyGuestWSSendsOwnerTokenAndReceivesPush(t *testing.T) {
	upgrader := websocket.Upgrader{CheckOrigin: func(r *http.Request) bool { return true }}

	var (
		mu          sync.Mutex
		ownerTokens = make(map[string]string)
	)
	guestWSReady := make(chan *websocket.Conn, 1)
	wsErr := make(chan string, 4)

	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost && r.URL.Path == "/v1/guest" {
			if r.Header.Get("Authorization") != "Bearer relay-secret" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			var req struct {
				ChannelID  string `json:"channel_id"`
				Mode       string `json:"mode"`
				TTLSeconds int    `json:"ttl_seconds"`
			}
			_ = json.NewDecoder(r.Body).Decode(&req)
			tok := "owner-tok-" + req.ChannelID
			mu.Lock()
			ownerTokens[req.ChannelID] = tok
			mu.Unlock()
			w.WriteHeader(http.StatusCreated)
			_ = json.NewEncoder(w).Encode(map[string]any{
				"ok":          true,
				"channel_id":  req.ChannelID,
				"mode":        req.Mode,
				"expires_at":  time.Now().UTC().Unix() + int64(req.TTLSeconds),
				"owner_token": tok,
			})
			return
		}

		if strings.HasPrefix(r.URL.Path, "/v1/channels/") && strings.HasSuffix(r.URL.Path, "/ws") {
			ch := strings.TrimSuffix(strings.TrimPrefix(r.URL.Path, "/v1/channels/"), "/ws")
			mu.Lock()
			expectedOwner, isGuest := ownerTokens[ch]
			mu.Unlock()

			if isGuest {
				if r.Header.Get("X-Airclipboard-Owner-Token") != expectedOwner {
					wsErr <- "missing or wrong X-Airclipboard-Owner-Token: " + r.Header.Get("X-Airclipboard-Owner-Token")
					w.WriteHeader(http.StatusForbidden)
					return
				}
				if r.Header.Get("Authorization") != "" || r.URL.Query().Get("token") != "" {
					wsErr <- "guest WS should not send relay token"
					w.WriteHeader(http.StatusBadRequest)
					return
				}
			} else if r.Header.Get("Authorization") != "Bearer relay-secret" && r.URL.Query().Get("token") != "relay-secret" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}

			conn, err := upgrader.Upgrade(w, r, nil)
			if err != nil {
				return
			}
			if isGuest {
				guestWSReady <- conn
			}
			for {
				if _, _, err := conn.ReadMessage(); err != nil {
					break
				}
			}
			_ = conn.Close()
			return
		}

		w.WriteHeader(http.StatusNotFound)
	}))
	t.Cleanup(relay.Close)

	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     relay.URL,
		RelayToken:   "relay-secret",
		DeviceName:   "Desktop-GuestWS",
		SenderID:     "sender-guest-ws",
		ListenAddr:   "127.0.0.1:0",
	}
	memClip := clipboard.NewMemoryProvider("")
	_, sockPath, cancelDaemon := startTestDaemon(t, cfg, "", memClip)
	defer cancelDaemon()

	sc := NewSocketClient(sockPath)
	ctx := context.Background()

	g, err := sc.CreateGuest(ctx, "write-only", 300, "")
	if err != nil {
		t.Fatalf("CreateGuest failed: %v", err)
	}

	var guestConn *websocket.Conn
	select {
	case msg := <-wsErr:
		t.Fatal(msg)
	case guestConn = <-guestWSReady:
	case <-time.After(3 * time.Second):
		t.Fatal("timed out waiting for write-only guest WebSocket connection")
	}

	// Parse guest key from the fragment (#c=...&k=...&m=w) and send an encrypted guest push.
	parsed, err := url.Parse(g.GuestURL)
	if err != nil {
		t.Fatalf("invalid guest_url %q: %v", g.GuestURL, err)
	}
	frag, err := url.ParseQuery(parsed.Fragment)
	if err != nil {
		t.Fatalf("invalid guest fragment %q: %v", parsed.Fragment, err)
	}
	gKey, err := crypto.DecodeB64URL(frag.Get("k"))
	if err != nil {
		t.Fatalf("decode guest key failed: %v", err)
	}
	env, err := crypto.EncryptEnvelope(gKey, g.ChannelID, "guest-web-1", "Guest Browser", "hello from guest")
	if err != nil {
		t.Fatalf("EncryptEnvelope failed: %v", err)
	}
	raw, _ := json.Marshal(env)
	if err := guestConn.WriteMessage(websocket.TextMessage, raw); err != nil {
		t.Fatalf("WriteMessage failed: %v", err)
	}

	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if got, _ := memClip.Read(); got == "hello from guest" {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	got, _ := memClip.Read()
	t.Fatalf("expected clipboard 'hello from guest', got %q", got)
}
