package transport

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestThreeTierRoutingPushAndPull(t *testing.T) {
	var directHits atomic.Int32
	var relayHits atomic.Int32
	var directStored, relayStored crypto.WireEnvelope

	directSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/push":
			directHits.Add(1)
			_ = json.NewDecoder(r.Body).Decode(&directStored)
			w.WriteHeader(http.StatusOK)
		case "/latest":
			_ = json.NewEncoder(w).Encode(directStored)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer directSrv.Close()

	relaySrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			relayHits.Add(1)
			_ = json.NewDecoder(r.Body).Decode(&relayStored)
			w.WriteHeader(http.StatusOK)
			return
		}
		_ = json.NewEncoder(w).Encode(relayStored)
	}))
	defer relaySrv.Close()

	client := NewClient(relaySrv.URL, "", []string{directSrv.URL})
	env := crypto.WireEnvelope{
		V:          1,
		ID:         "msg-1",
		SenderID:   "dev-1",
		Nonce:      "oKGio6Slpqeoqaqr",
		Ciphertext: "abc",
	}

	res, err := client.Push(context.Background(), "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo", env)
	if err != nil {
		t.Fatalf("Push failed: %v", err)
	}
	if res.Route != "direct+relay" || directHits.Load() != 1 || relayHits.Load() != 1 {
		t.Fatalf("unexpected push result: %+v (direct=%d relay=%d)", res, directHits.Load(), relayHits.Load())
	}

	got, route, err := client.Pull(context.Background(), "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo", false)
	if err != nil {
		t.Fatalf("Pull failed: %v", err)
	}
	if route != "direct" || got.ID != "msg-1" {
		t.Fatalf("expected direct pull of msg-1, got route=%s env=%+v", route, got)
	}
}
