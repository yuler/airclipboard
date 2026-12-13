package daemon

import (
	"bytes"
	"context"
	"encoding/json"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestDaemonDirectPortConflictNonFatalAndConfigRecovery(t *testing.T) {
	// Occupy a local port first.
	blocker, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer blocker.Close()
	occupiedAddr := blocker.Addr().String()

	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     "http://127.0.0.1:1",
		DeviceName:   "MacTest",
		SenderID:     "mac-1",
		ListenAddr:   occupiedAddr,
	}
	dir, err := os.MkdirTemp("/tmp", "ac-*")
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(dir)
	sockPath := filepath.Join(dir, "d.sock")
	cfgPath := filepath.Join(dir, "config.json")

	d, err := New(cfg, clipboard.NewMemoryProvider(""), sockPath)
	if err != nil {
		t.Fatal(err)
	}
	d.SetConfigPath(cfgPath)

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- d.Run(ctx) }()

	sc := NewSocketClient(sockPath)
	var st *Status
	for i := 0; i < 40; i++ {
		if st, err = sc.Status(context.Background()); err == nil {
			break
		}
		time.Sleep(25 * time.Millisecond)
	}
	if err != nil {
		t.Fatalf("daemon socket should still come up on port conflict: %v", err)
	}
	if st.DirectReady {
		t.Fatalf("expected DirectReady=false when port is occupied")
	}
	if st.DirectError == "" {
		t.Fatalf("expected DirectError to be populated when port is occupied")
	}

	// Updating to the still-occupied port should fail cleanly.
	if _, err := sc.UpdateConfig(context.Background(), ConfigUpdateRequest{ListenAddr: &occupiedAddr}); err == nil {
		t.Fatalf("expected UpdateConfig to reject occupied port")
	}

	// Updating to an available port ("127.0.0.1:0") should recover cleanly.
	freeAddr := "127.0.0.1:0"
	newName := "MacRenamed"
	st2, err := sc.UpdateConfig(context.Background(), ConfigUpdateRequest{
		DeviceName: &newName,
		ListenAddr: &freeAddr,
	})
	if err != nil {
		t.Fatalf("UpdateConfig to free port failed: %v", err)
	}
	if !st2.DirectReady || st2.DirectError != "" {
		t.Fatalf("expected DirectReady=true and no DirectError after recovery, got %+v", st2)
	}
	if st2.DeviceName != "MacRenamed" {
		t.Fatalf("expected updated DeviceName, got %q", st2.DeviceName)
	}

	cancel()
	<-done
}

func TestDirectHelloTracksPeer(t *testing.T) {
	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     "http://127.0.0.1:1",
		DeviceName:   "MacHost",
		SenderID:     "mac-host",
		ListenAddr:   "127.0.0.1:0",
	}
	d, err := New(cfg, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go func() { _ = d.Run(ctx) }()

	var directAddr string
	for i := 0; i < 40; i++ {
		if directAddr = d.DirectAddr(); directAddr != "" {
			break
		}
		time.Sleep(25 * time.Millisecond)
	}
	if directAddr == "" {
		t.Fatalf("direct listener did not start")
	}

	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		t.Fatal(err)
	}
	env, err := crypto.EncryptEnvelope(encKey, chID, "iphone-1", "iPhone 16 Pro", "hello")
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := json.Marshal(env)
	resp, err := http.Post("http://"+directAddr+"/hello", "application/json", bytes.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 from /hello, got %d", resp.StatusCode)
	}

	st := d.Status()
	if len(st.Peers) != 1 || st.Peers[0].Name != "iPhone 16 Pro" || st.Peers[0].SenderID != "iphone-1" {
		t.Fatalf("unexpected peers in status: %+v", st.Peers)
	}
	if uri, err := d.PairingURI(); err != nil || !strings.Contains(uri, "n=MacHost") {
		t.Fatalf("expected pairing URI to contain n=MacHost, got %q (err=%v)", uri, err)
	}
}
