package daemon

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestDaemonDirectPushDedupAndSocketAPI(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "Desktop-A",
		SenderID:     "sender-desktop-a",
		ListenAddr:   "127.0.0.1:0",
	}
	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		t.Fatal(err)
	}

	memClip := clipboard.NewMemoryProvider("")
	tmpDir, err := os.MkdirTemp("/tmp", "ac-*")
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(tmpDir)
	sockPath := filepath.Join(tmpDir, "d.sock")
	d, err := New(cfg, memClip, sockPath)
	if err != nil {
		t.Fatal(err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	runErr := make(chan error, 1)
	go func() { runErr <- d.Run(ctx) }()

	// Wait until direct listener is up
	var directAddr string
	for i := 0; i < 40; i++ {
		select {
		case err := <-runErr:
			t.Fatalf("daemon exited early: %v", err)
		default:
		}
		if addr := d.DirectAddr(); addr != "" {
			directAddr = addr
			break
		}
		time.Sleep(25 * time.Millisecond)
	}
	if directAddr == "" {
		t.Fatal("daemon direct listener did not start")
	}

	// Send encrypted envelope from another device to /push
	env, err := crypto.EncryptEnvelope(encKey, chID, "sender-phone-1", "iPhone 16", "hello from phone")
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := json.Marshal(env)
	resp, err := http.Post("http://"+directAddr+"/push", "application/json", bytes.NewReader(raw))
	if err != nil {
		t.Fatalf("direct push failed: %v", err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d", resp.StatusCode)
	}

	got, _ := memClip.Read()
	if got != "hello from phone" {
		t.Fatalf("clipboard mismatch: got %q", got)
	}

	// Self-echo envelope must be ignored
	echoEnv, _ := crypto.EncryptEnvelope(encKey, chID, cfg.SenderID, cfg.DeviceName, "should-be-ignored")
	rawEcho, _ := json.Marshal(echoEnv)
	resp, err = http.Post("http://"+directAddr+"/push", "application/json", bytes.NewReader(rawEcho))
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	got, _ = memClip.Read()
	if got != "hello from phone" {
		t.Fatalf("echo-loop protection failed, clipboard became %q", got)
	}

	// Verify Unix Socket API (status / pause / resume)
	sc := NewSocketClient(sockPath)
	st, err := sc.Status(ctx)
	if err != nil {
		t.Fatalf("socket status failed: %v", err)
	}
	if st.Paused || st.DeviceName != "Desktop-A" {
		t.Fatalf("unexpected status: %+v", st)
	}
	st, err = sc.Pause(ctx)
	if err != nil || !st.Paused {
		t.Fatalf("pause failed: err=%v st=%+v", err, st)
	}
	st, err = sc.Resume(ctx)
	if err != nil || st.Paused {
		t.Fatalf("resume failed: err=%v st=%+v", err, st)
	}
}
