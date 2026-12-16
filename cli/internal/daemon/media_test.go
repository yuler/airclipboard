package daemon

import (
	"bytes"
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func newTestDaemonForMedia(t *testing.T, relayURL string) (*Daemon, *clipboard.MemoryProvider, string, []byte) {
	t.Helper()
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatalf("generate secret: %v", err)
	}
	cfg := &config.Config{
		MasterSecret: secret,
		RelayURL:     relayURL,
		DeviceName:   "Linux-Test",
		SenderID:     "linux-1",
		ListenAddr:   "127.0.0.1:0",
	}
	clip := clipboard.NewMemoryProvider("")
	d, err := New(cfg, clip, "")
	if err != nil {
		t.Fatalf("daemon.New: %v", err)
	}
	d.SetInboxDir(t.TempDir())
	chID, encKey, err := cfg.DerivedKeys()
	if err != nil {
		t.Fatalf("derived keys: %v", err)
	}
	return d, clip, chID, encKey
}

func TestHandleIncomingImageWritesClipboardAndRecordsMetadata(t *testing.T) {
	d, clip, chID, encKey := newTestDaemonForMedia(t, "")
	imgBytes := []byte{0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a, 0xde, 0xad, 0xbe, 0xef}

	env, err := crypto.EncryptMediaEnvelope(encKey, chID, "ios-1", "iPhone 16", crypto.KindImage, "image/png", "screen.png", imgBytes, 800, 600)
	if err != nil {
		t.Fatalf("encrypt image: %v", err)
	}
	if err := d.handleIncoming(encKey, chID, env, "direct"); err != nil {
		t.Fatalf("handleIncoming image: %v", err)
	}

	gotBytes, gotMime, err := clip.ReadImage()
	if err != nil {
		t.Fatalf("read image from clipboard: %v", err)
	}
	if !bytes.Equal(gotBytes, imgBytes) || gotMime != "image/png" {
		t.Fatalf("clipboard image mismatch: mime=%s len=%d", gotMime, len(gotBytes))
	}

	recent := d.Recent()
	if len(recent) != 1 {
		t.Fatalf("expected 1 recent item, got %d", len(recent))
	}
	if recent[0].Kind != crypto.KindImage || recent[0].Filename != "screen.png" || recent[0].ByteSize != len(imgBytes) || recent[0].Width != 800 || recent[0].Height != 600 {
		t.Fatalf("unexpected recent metadata: %+v", recent[0])
	}
}

func TestHandleIncomingFileSavesSafelyWithoutPathTraversal(t *testing.T) {
	d, _, chID, encKey := newTestDaemonForMedia(t, "")
	fileBytes := []byte("%PDF-1.7 sample pdf content")

	env, err := crypto.EncryptMediaEnvelope(encKey, chID, "ios-1", "iPhone 16", crypto.KindFile, "application/pdf", "../../etc/passwd", fileBytes, 0, 0)
	if err != nil {
		t.Fatalf("encrypt file: %v", err)
	}
	if err := d.handleIncoming(encKey, chID, env, "relay"); err != nil {
		t.Fatalf("handleIncoming file: %v", err)
	}

	recent := d.Recent()
	if len(recent) != 1 {
		t.Fatalf("expected 1 recent item, got %d", len(recent))
	}
	saved := recent[0].SavedPath
	if saved == "" {
		t.Fatal("expected SavedPath to be set")
	}
	inboxDir := filepath.Clean(d.InboxDir())
	if !strings.HasPrefix(filepath.Clean(saved), inboxDir+string(filepath.Separator)) {
		t.Fatalf("saved path escaped inbox dir: %s (inbox: %s)", saved, inboxDir)
	}
	onDisk, err := os.ReadFile(saved)
	if err != nil {
		t.Fatalf("read saved file: %v", err)
	}
	if !bytes.Equal(onDisk, fileBytes) {
		t.Fatalf("saved file content mismatch")
	}
}

func TestPushFileRoundTrip(t *testing.T) {
	var receivedBody []byte
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var buf bytes.Buffer
		_, _ = buf.ReadFrom(r.Body)
		receivedBody = buf.Bytes()
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	}))
	defer srv.Close()

	d, _, _, _ := newTestDaemonForMedia(t, srv.URL)
	tmpFile := filepath.Join(t.TempDir(), "report.txt")
	if err := os.WriteFile(tmpFile, []byte("hello rich media"), 0o600); err != nil {
		t.Fatalf("write temp file: %v", err)
	}

	res, err := d.PushFile(context.Background(), tmpFile)
	if err != nil {
		t.Fatalf("PushFile: %v", err)
	}
	if !res.RelayOK || len(receivedBody) == 0 {
		t.Fatalf("expected relay push to succeed, got %+v", res)
	}
	recent := d.Recent()
	if len(recent) != 1 || recent[0].Kind != crypto.KindFile || recent[0].Filename != "report.txt" {
		t.Fatalf("unexpected recent item after PushFile: %+v", recent)
	}
}
