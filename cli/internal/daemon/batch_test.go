package daemon

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestPreflightBatchPaths(t *testing.T) {
	dir := t.TempDir()
	sub := filepath.Join(dir, "subdir")
	if err := os.Mkdir(sub, 0o755); err != nil {
		t.Fatal(err)
	}
	empty := filepath.Join(dir, "empty.txt")
	if err := os.WriteFile(empty, nil, 0o644); err != nil {
		t.Fatal(err)
	}
	small := filepath.Join(dir, "a.txt")
	if err := os.WriteFile(small, []byte("hello"), 0o644); err != nil {
		t.Fatal(err)
	}
	big := filepath.Join(dir, "big.bin")
	if err := os.WriteFile(big, make([]byte, crypto.MaxMediaBytes+10), 0o644); err != nil {
		t.Fatal(err)
	}

	// Without LAN direct, >4 MiB is skipped.
	valid, skipped := PreflightBatchPaths([]string{sub, empty, small, big}, false)
	if len(valid) != 1 || valid[0] != small {
		t.Fatalf("expected only small file valid without LAN, got %v", valid)
	}
	if len(skipped) != 3 {
		t.Fatalf("expected 3 skipped items, got %d", len(skipped))
	}

	// With LAN direct, >4 MiB <= 100 MiB is valid.
	validLAN, skippedLAN := PreflightBatchPaths([]string{sub, empty, small, big}, true)
	if len(validLAN) != 2 {
		t.Fatalf("expected 2 valid items with LAN, got %v", validLAN)
	}
	if len(skippedLAN) != 2 {
		t.Fatalf("expected 2 skipped items with LAN, got %d", len(skippedLAN))
	}
}

func TestPushSaveAndWriteBatch(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "TestMac",
		SenderID:     "sender-test",
	}
	mem := clipboard.NewMemoryProvider("initial")
	d, err := New(cfg, mem, "")
	if err != nil {
		t.Fatal(err)
	}
	d.mu.Lock()
	d.directAddr = "127.0.0.1:47892"
	d.mu.Unlock()
	d.SetInboxDir(t.TempDir())
	d.SetMediaCacheDir(t.TempDir())

	srcDir := t.TempDir()
	f1 := filepath.Join(srcDir, "one.txt")
	f2 := filepath.Join(srcDir, "two.txt")
	if err := os.WriteFile(f1, []byte("alpha"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(f2, []byte("beta"), 0o644); err != nil {
		t.Fatal(err)
	}

	res, err := d.PushBatch(context.Background(), []string{f1, f2})
	if err != nil {
		t.Fatalf("PushBatch failed: %v", err)
	}
	if res.BatchID == "" || res.Total != 2 || len(res.Sent) != 2 {
		t.Fatalf("unexpected PushBatch result: %+v", res)
	}

	outDir := filepath.Join(t.TempDir(), "saved")
	saveRes, err := d.SaveBatch(context.Background(), res.BatchID, outDir)
	if err != nil {
		t.Fatalf("SaveBatch failed: %v", err)
	}
	if len(saveRes.SavedPaths) != 2 || len(saveRes.Failed) != 0 {
		t.Fatalf("unexpected SaveBatch result: %+v", saveRes)
	}

	// Verify incoming batch does not overwrite system clipboard.
	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		t.Fatal(err)
	}
	env, err := crypto.EncryptMediaEnvelopeWithBatch(
		encKey, chID, "remote-iphone", "iPhone 16",
		crypto.KindFile, "text/plain", "note.txt", []byte("from-phone"), 0, 0,
		crypto.BatchMeta{ID: "batch-rx-1", Index: 0, Total: 2},
	)
	if err != nil {
		t.Fatal(err)
	}
	if err := d.handleIncoming(encKey, chID, env, "direct"); err != nil {
		t.Fatalf("handleIncoming failed: %v", err)
	}
	if got, _ := mem.Read(); got != "initial" {
		t.Fatalf("expected system clipboard unchanged on batch receive, got %q", got)
	}
	paths, err := d.WriteBatchToClipboard("batch-rx-1")
	if err != nil || len(paths) != 1 {
		t.Fatalf("WriteBatchToClipboard failed: paths=%v err=%v", paths, err)
	}
	gotURLs, err := mem.ReadFileURLs()
	if err != nil || len(gotURLs) != 1 {
		t.Fatalf("expected 1 file URL in clipboard, got %v err=%v", gotURLs, err)
	}
}
