package daemon

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"image"
	"image/color"
	"image/png"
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
	d.SetMediaCacheDir(t.TempDir())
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

func makeTestPNG(t *testing.T, w, h int) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			img.SetRGBA(x, y, color.RGBA{
				R: uint8((x*7 + y*13) & 0xff),
				G: uint8((x*17 + y*3) & 0xff),
				B: uint8((x*5 + y*19) & 0xff),
				A: 255,
			})
		}
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatalf("encode png: %v", err)
	}
	return buf.Bytes()
}

func TestWriteRecentAndRebroadcastAndDeleteImageCache(t *testing.T) {
	var pushed int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pushed++
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	}))
	defer srv.Close()

	d, clip, chID, encKey := newTestDaemonForMedia(t, srv.URL)
	imgBytes := makeTestPNG(t, 16, 12)

	env, err := crypto.EncryptMediaEnvelope(encKey, chID, "ios-1", "iPhone 16", crypto.KindImage, "image/png", "photo.png", imgBytes, 0, 0)
	if err != nil {
		t.Fatalf("encrypt image: %v", err)
	}
	if err := d.handleIncoming(encKey, chID, env, "direct"); err != nil {
		t.Fatalf("handleIncoming: %v", err)
	}

	recent := d.Recent()
	if len(recent) != 1 {
		t.Fatalf("expected 1 recent item, got %d", len(recent))
	}
	cachePath := recent[0].SavedPath
	if cachePath == "" {
		t.Fatal("expected cached image SavedPath to be set")
	}
	if recent[0].Width != 16 || recent[0].Height != 12 {
		t.Fatalf("expected auto-detected dimensions 16x12, got %dx%d", recent[0].Width, recent[0].Height)
	}

	// Overwrite clipboard with something else, then WriteRecent should restore the image.
	if err := clip.WriteImage([]byte("other"), "image/png"); err != nil {
		t.Fatalf("overwrite clipboard: %v", err)
	}
	if err := d.WriteRecent(recent[0].ID); err != nil {
		t.Fatalf("WriteRecent image: %v", err)
	}
	got, gotMime, err := clip.ReadImage()
	if err != nil || !bytes.Equal(got, imgBytes) || gotMime != "image/png" {
		t.Fatalf("WriteRecent did not restore image: err=%v mime=%s len=%d", err, gotMime, len(got))
	}

	// RebroadcastRecent should push the image again.
	if _, err := d.RebroadcastRecent(context.Background(), recent[0].ID); err != nil {
		t.Fatalf("RebroadcastRecent image: %v", err)
	}
	if pushed == 0 {
		t.Fatal("expected RebroadcastRecent to push to relay")
	}

	// DeleteRecent should remove the cached preview file.
	if err := d.DeleteRecent(context.Background(), recent[0].ID); err != nil {
		t.Fatalf("DeleteRecent: %v", err)
	}
	if _, err := os.Stat(cachePath); !os.IsNotExist(err) {
		t.Fatalf("expected cache file %s to be removed on delete, err=%v", cachePath, err)
	}
}

func TestPushClipboardImageFallback(t *testing.T) {
	var pushed int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pushed++
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	}))
	defer srv.Close()

	d, clip, _, _ := newTestDaemonForMedia(t, srv.URL)
	imgBytes := makeTestPNG(t, 20, 10)
	if err := clip.WriteImage(imgBytes, "image/png"); err != nil {
		t.Fatalf("WriteImage: %v", err)
	}
	res, err := d.PushClipboard(context.Background())
	if err != nil {
		t.Fatalf("PushClipboard: %v", err)
	}
	if !res.RelayOK || pushed != 1 {
		t.Fatalf("expected relay push, got res=%+v pushed=%d", res, pushed)
	}
	recent := d.Recent()
	if len(recent) != 1 || recent[0].Kind != crypto.KindImage || recent[0].Width != 20 || recent[0].Height != 10 {
		t.Fatalf("unexpected recent after PushClipboard image: %+v", recent)
	}
}

func TestPrepareImageForSendCompressesOversizedPNG(t *testing.T) {
	// Generate a noisy PNG that exceeds the 3 MiB target.
	img := image.NewRGBA(image.Rect(0, 0, 1400, 1400))
	var x uint32 = 0x12345678
	for i := 0; i < len(img.Pix); i += 4 {
		x ^= x << 13
		x ^= x >> 17
		x ^= x << 5
		img.Pix[i] = byte(x)
		img.Pix[i+1] = byte(x >> 8)
		img.Pix[i+2] = byte(x >> 16)
		img.Pix[i+3] = 255
	}
	var pngBuf bytes.Buffer
	if err := png.Encode(&pngBuf, img); err != nil {
		t.Fatalf("encode large png: %v", err)
	}
	if pngBuf.Len() <= targetImageBytes {
		t.Fatalf("expected generated PNG > %d bytes, got %d", targetImageBytes, pngBuf.Len())
	}

	out, mime, w, h, err := PrepareImageForSend(pngBuf.Bytes(), "image/png")
	if err != nil {
		t.Fatalf("PrepareImageForSend: %v", err)
	}
	if mime != "image/jpeg" {
		t.Fatalf("expected compressed mime image/jpeg, got %q", mime)
	}
	if len(out) > crypto.MaxMediaBytes {
		t.Fatalf("expected compressed size <= %d, got %d", crypto.MaxMediaBytes, len(out))
	}
	if w != 1400 || h != 1400 {
		t.Fatalf("expected 1400x1400, got %dx%d", w, h)
	}
}

func TestSocketPushImagePathAndBase64(t *testing.T) {
	pushed := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			pushed++
		}
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	d, _, _, _ := newTestDaemonForMedia(t, srv.URL)
	mux := d.socketMux(context.Background())

	imgBytes := makeTestPNG(t, 16, 12)
	imgPath := filepath.Join(t.TempDir(), "shot.png")
	if err := os.WriteFile(imgPath, imgBytes, 0o600); err != nil {
		t.Fatalf("write temp image: %v", err)
	}

	// 1. Push via image_path
	bodyPath, _ := json.Marshal(map[string]any{
		"image_path": imgPath,
		"mime":       "image/png",
		"filename":   "shot.png",
	})
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPost, "/push", bytes.NewReader(bodyPath))
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("POST /push image_path: expected 200, got %d (%s)", rec.Code, rec.Body.String())
	}

	// 2. Push via image_base64
	bodyB64, _ := json.Marshal(map[string]any{
		"image_base64": base64.StdEncoding.EncodeToString(imgBytes),
		"mime":         "image/png",
	})
	rec2 := httptest.NewRecorder()
	req2 := httptest.NewRequest(http.MethodPost, "/push", bytes.NewReader(bodyB64))
	mux.ServeHTTP(rec2, req2)
	if rec2.Code != http.StatusOK {
		t.Fatalf("POST /push image_base64: expected 200, got %d (%s)", rec2.Code, rec2.Body.String())
	}

	if pushed != 2 {
		t.Fatalf("expected 2 relay pushes, got %d", pushed)
	}
	recent := d.Recent()
	if len(recent) != 2 {
		t.Fatalf("expected 2 recent items, got %d", len(recent))
	}
	if recent[0].Kind != crypto.KindImage || recent[0].Width != 16 || recent[0].Height != 12 {
		t.Fatalf("unexpected recent item: %+v", recent[0])
	}
}

func TestSocketRecentMediaEndpoint(t *testing.T) {
	d, _, chID, encKey := newTestDaemonForMedia(t, "http://127.0.0.1:1")
	imgBytes := makeTestPNG(t, 10, 8)
	env, err := crypto.EncryptMediaEnvelope(encKey, chID, "ios-1", "iPhone", crypto.KindImage, "image/png", "pic.png", imgBytes, 10, 8)
	if err != nil {
		t.Fatal(err)
	}
	if err := d.handleIncoming(encKey, chID, env, "direct"); err != nil {
		t.Fatal(err)
	}
	mux := d.socketMux(context.Background())

	req := httptest.NewRequest(http.MethodGet, "/recent/"+env.ID+"/media", nil)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /recent/{id}/media status = %d, want 200", rec.Code)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "image/png" {
		t.Fatalf("Content-Type = %q, want image/png", ct)
	}
	if !bytes.Equal(rec.Body.Bytes(), imgBytes) {
		t.Fatalf("body mismatch: got %d bytes, want %d", rec.Body.Len(), len(imgBytes))
	}

	// Non-existent ID returns 404.
	req404 := httptest.NewRequest(http.MethodGet, "/recent/missing-id/media", nil)
	rec404 := httptest.NewRecorder()
	mux.ServeHTTP(rec404, req404)
	if rec404.Code != http.StatusNotFound {
		t.Fatalf("missing ID status = %d, want 404", rec404.Code)
	}
}

func TestRecentMediaRewritesDeletedCacheFile(t *testing.T) {
	d, _, chID, encKey := newTestDaemonForMedia(t, "http://127.0.0.1:1")
	imgBytes := makeTestPNG(t, 12, 9)
	env, err := crypto.EncryptMediaEnvelope(encKey, chID, "ios-1", "iPhone", crypto.KindImage, "image/png", "pic.png", imgBytes, 12, 9)
	if err != nil {
		t.Fatal(err)
	}
	if err := d.handleIncoming(encKey, chID, env, "direct"); err != nil {
		t.Fatal(err)
	}
	recent := d.Recent()
	if len(recent) != 1 || recent[0].SavedPath == "" {
		t.Fatalf("expected initial SavedPath, got %+v", recent)
	}
	origPath := recent[0].SavedPath
	if err := os.Remove(origPath); err != nil {
		t.Fatalf("remove cache file: %v", err)
	}

	mux := d.socketMux(context.Background())
	req := httptest.NewRequest(http.MethodGet, "/recent/"+env.ID+"/media", nil)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /recent/{id}/media after cache purge = %d, want 200", rec.Code)
	}
	if !bytes.Equal(rec.Body.Bytes(), imgBytes) {
		t.Fatalf("body mismatch: got %d bytes, want %d", rec.Body.Len(), len(imgBytes))
	}

	updated := d.Recent()
	if len(updated) != 1 || updated[0].SavedPath == "" {
		t.Fatalf("expected SavedPath to be restored, got %+v", updated)
	}
	restored, err := os.ReadFile(updated[0].SavedPath)
	if err != nil {
		t.Fatalf("expected rewritten cache file at %q: %v", updated[0].SavedPath, err)
	}
	if !bytes.Equal(restored, imgBytes) {
		t.Fatalf("rewritten cache file mismatch")
	}
}
