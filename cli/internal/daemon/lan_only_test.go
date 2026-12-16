package daemon

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

// shortSocketPath returns a socket path under a short /tmp directory so the
// full path stays within the macOS AF_UNIX limit (104 bytes), which the long
// t.TempDir() path (it embeds the test name) can exceed.
func shortSocketPath(t *testing.T) string {
	t.Helper()
	dir, err := os.MkdirTemp("/tmp", "ac-*")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	return filepath.Join(dir, "d.sock")
}

func TestPushTextLANOnlySucceedsWithoutRelay(t *testing.T) {
	ms, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{
		MasterSecret: ms,
		RelayURL:     "", // LAN-only mode
		ListenAddr:   "127.0.0.1:0",
		DeviceName:   "test-linux",
		SenderID:     "sender-1",
	}
	clip := clipboard.NewMemoryProvider("hello-lan-only")
	sockPath := shortSocketPath(t)
	d, err := New(cfg, clip, sockPath)
	if err != nil {
		t.Fatal(err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- d.Run(ctx) }()

	deadline := time.Now().Add(3 * time.Second)
	for d.DirectAddr() == "" && time.Now().Before(deadline) {
		time.Sleep(20 * time.Millisecond)
	}
	if d.DirectAddr() == "" {
		t.Fatal("direct server did not start")
	}

	res, err := d.PushText(ctx, "hello-lan-only")
	if err != nil {
		t.Fatalf("expected LAN-only PushText to succeed, got error: %v", err)
	}
	if res.Route != "direct" {
		t.Fatalf("expected route=direct, got %q", res.Route)
	}
	if recent := d.Recent(); len(recent) != 1 || recent[0].Text != "hello-lan-only" {
		t.Fatalf("expected payload recorded in recent history, got %+v", recent)
	}

	cancel()
	<-done
}

func TestUpdateConfigCanDisableRelayURL(t *testing.T) {
	ms, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{
		MasterSecret: ms,
		RelayURL:     "http://192.168.1.10:47891",
		ListenAddr:   "127.0.0.1:0",
		DeviceName:   "test-linux",
		SenderID:     "sender-1",
	}
	cfg.EnsureGroups()
	d, err := New(cfg, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatal(err)
	}
	d.SetConfigPath(filepath.Join(t.TempDir(), "config.json"))

	empty := ""
	st, err := d.UpdateConfig(ConfigUpdateRequest{RelayURL: &empty})
	if err != nil {
		t.Fatalf("UpdateConfig failed: %v", err)
	}
	if st.RelayURL != "" {
		t.Fatalf("expected RelayURL to be cleared, got %q", st.RelayURL)
	}
	if len(st.Groups) > 0 && st.Groups[0].RelayURL != "" {
		t.Fatalf("expected active group RelayURL to be cleared, got %q", st.Groups[0].RelayURL)
	}
}

func TestSingleInstanceSocketLockRejectsDuplicateDaemon(t *testing.T) {
	sockPath := shortSocketPath(t)
	d1, err := New(nil, clipboard.NewMemoryProvider(""), sockPath)
	if err != nil {
		t.Fatal(err)
	}
	d2, err := New(nil, clipboard.NewMemoryProvider(""), sockPath)
	if err != nil {
		t.Fatal(err)
	}

	ctx1, cancel1 := context.WithCancel(context.Background())
	defer cancel1()
	done1 := make(chan error, 1)
	go func() { done1 <- d1.Run(ctx1) }()

	// Wait for d1's socket to be listening
	sc := NewSocketClient(sockPath)
	ready := false
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if _, err := sc.Status(context.Background()); err == nil {
			ready = true
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if !ready {
		t.Fatal("first daemon did not start listening")
	}

	err2 := d2.Run(context.Background())
	if err2 == nil || !strings.Contains(err2.Error(), "already running") {
		t.Fatalf("expected duplicate daemon to be rejected, got: %v", err2)
	}

	cancel1()
	<-done1
}
