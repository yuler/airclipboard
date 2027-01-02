package daemon

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func newPairedDaemonPair(t *testing.T, relayURL string) (sender, receiver *Daemon, chID string, encKey []byte) {
	t.Helper()
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatalf("generate secret: %v", err)
	}
	cfgA := &config.Config{
		MasterSecret: secret,
		RelayURL:     relayURL,
		DeviceName:   "Mac-Sender",
		SenderID:     "mac-sender-1",
		ListenAddr:   "127.0.0.1:0",
	}
	cfgB := &config.Config{
		MasterSecret: secret,
		RelayURL:     relayURL,
		DeviceName:   "Linux-Receiver",
		SenderID:     "linux-recv-1",
		ListenAddr:   "127.0.0.1:0",
	}
	sender, err = New(cfgA, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatalf("new sender: %v", err)
	}
	receiver, err = New(cfgB, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatalf("new receiver: %v", err)
	}
	sender.SetInboxDir(t.TempDir())
	sender.SetMediaCacheDir(t.TempDir())
	receiver.SetInboxDir(t.TempDir())
	receiver.SetMediaCacheDir(t.TempDir())

	chID, encKey, err = cfgA.DerivedKeys()
	if err != nil {
		t.Fatalf("derived keys: %v", err)
	}
	return sender, receiver, chID, encKey
}

func TestLANBlobPushServeAndDownloadRoundTrip(t *testing.T) {
	var pushedEnv crypto.WireEnvelope
	relaySrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			_ = json.NewDecoder(r.Body).Decode(&pushedEnv)
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	}))
	defer relaySrv.Close()

	sender, receiver, chID, encKey := newPairedDaemonPair(t, relaySrv.URL)

	// Start sender's Direct HTTP server.
	senderDirect := httptest.NewServer(sender.directMux())
	defer senderDirect.Close()
	sender.mu.Lock()
	sender.directAddr = senderDirect.Listener.Addr().String()
	sender.mu.Unlock()

	// Create a 4 MiB + 64 KiB file (> 4 MiB inline limit, <= 100 MiB LAN blob cap).
	const fileSize = crypto.MaxMediaBytes + 64*1024
	blobBytes := make([]byte, fileSize)
	for i := range blobBytes {
		blobBytes[i] = byte((i*13 + 5) & 0xff)
	}
	srcPath := filepath.Join(t.TempDir(), "clip.mp4")
	if err := os.WriteFile(srcPath, blobBytes, 0o600); err != nil {
		t.Fatalf("write src video: %v", err)
	}
	thumb := base64.StdEncoding.EncodeToString([]byte{0xff, 0xd8, 0xff, 0xd9})

	// Push via socket API POST /push with file_path.
	senderSock := sender.socketMux(context.Background())
	reqBody, _ := json.Marshal(map[string]any{
		"file_path":        srcPath,
		"mime":             "video/mp4",
		"filename":         "clip.mp4",
		"width":            1920,
		"height":           1080,
		"duration":         12.5,
		"thumbnail_base64": thumb,
	})
	rec := httptest.NewRecorder()
	senderSock.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/push", bytes.NewReader(reqBody)))
	if rec.Code != http.StatusOK {
		t.Fatalf("POST /push file_path status = %d, body = %s", rec.Code, rec.Body.String())
	}

	// Verify metadata-only envelope was broadcast.
	payload, err := crypto.DecryptEnvelope(encKey, chID, pushedEnv)
	if err != nil {
		t.Fatalf("decrypt pushed envelope: %v", err)
	}
	if !payload.IsLANBlob() || payload.Data != "" || payload.ByteSize != fileSize || payload.Duration != 12.5 || payload.Thumbnail != thumb {
		t.Fatalf("unexpected LAN blob payload: %+v", payload)
	}

	// Verify GET /blobs/{blob_id} rejects wrong/missing channel header with 403.
	req403, _ := http.NewRequest(http.MethodGet, senderDirect.URL+"/blobs/"+payload.BlobID, nil)
	req403.Header.Set("X-Airclipboard-Channel", "wrong-channel-id")
	resp403, err := http.DefaultClient.Do(req403)
	if err != nil {
		t.Fatalf("GET /blobs wrong channel: %v", err)
	}
	_ = resp403.Body.Close()
	if resp403.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403 for wrong channel, got %d", resp403.StatusCode)
	}

	// Verify GET /blobs/{blob_id} sets X-Airclipboard-Plain-Size.
	reqOK, _ := http.NewRequest(http.MethodGet, senderDirect.URL+"/blobs/"+payload.BlobID, nil)
	reqOK.Header.Set("X-Airclipboard-Channel", chID)
	respOK, err := http.DefaultClient.Do(reqOK)
	if err != nil {
		t.Fatalf("GET /blobs ok: %v", err)
	}
	_ = respOK.Body.Close()
	if respOK.StatusCode != http.StatusOK {
		t.Fatalf("expected 200, got %d", respOK.StatusCode)
	}
	if gotSize := respOK.Header.Get("X-Airclipboard-Plain-Size"); gotSize != strconv.Itoa(fileSize) {
		t.Fatalf("X-Airclipboard-Plain-Size = %q, want %d", gotSize, fileSize)
	}

	// Inject senderDirect.URL into metadata DirectURLs and deliver to receiver.
	receiver.allowLoopbackDirectURLs = true
	payload.DirectURLs = []string{senderDirect.URL}
	envWithURL, err := crypto.EncryptPayload(encKey, chID, "mac-sender-1", payload)
	if err != nil {
		t.Fatalf("re-encrypt payload: %v", err)
	}
	if err := receiver.handleIncoming(encKey, chID, envWithURL, "relay"); err != nil {
		t.Fatalf("receiver handleIncoming: %v", err)
	}
	recvRecent := receiver.Recent()
	if len(recvRecent) != 1 || !recvRecent[0].LANOnly || recvRecent[0].BlobID != payload.BlobID || recvRecent[0].SavedPath != "" {
		t.Fatalf("unexpected receiver recent before download: %+v", recvRecent)
	}

	// Download via receiver socket API POST /recent/{id}/download.
	recvSock := receiver.socketMux(context.Background())
	dlRec := httptest.NewRecorder()
	recvSock.ServeHTTP(dlRec, httptest.NewRequest(http.MethodPost, "/recent/"+envWithURL.ID+"/download", nil))
	if dlRec.Code != http.StatusOK {
		t.Fatalf("POST /recent/{id}/download status = %d, body = %s", dlRec.Code, dlRec.Body.String())
	}
	var dlResp struct {
		OK        bool   `json:"ok"`
		SavedPath string `json:"saved_path"`
		ByteSize  int64  `json:"byte_size"`
	}
	if err := json.Unmarshal(dlRec.Body.Bytes(), &dlResp); err != nil {
		t.Fatalf("decode download resp: %v", err)
	}
	if !dlResp.OK || dlResp.ByteSize != fileSize || dlResp.SavedPath == "" {
		t.Fatalf("unexpected download response: %+v", dlResp)
	}
	downloaded, err := os.ReadFile(dlResp.SavedPath)
	if err != nil {
		t.Fatalf("read downloaded file: %v", err)
	}
	if !bytes.Equal(downloaded, blobBytes) {
		t.Fatal("downloaded file content mismatch")
	}

	// Verify receiver's RecentPayload now has SavedPath populated.
	recvRecent = receiver.Recent()
	if recvRecent[0].SavedPath != dlResp.SavedPath {
		t.Fatalf("receiver SavedPath not updated: got %q, want %q", recvRecent[0].SavedPath, dlResp.SavedPath)
	}

	// RebroadcastRecent on receiver should work from SavedPath.
	receiver.mu.Lock()
	receiver.directAddr = "127.0.0.1:41920"
	receiver.mu.Unlock()
	if _, err := receiver.RebroadcastRecent(context.Background(), envWithURL.ID); err != nil {
		t.Fatalf("RebroadcastRecent LAN blob: %v", err)
	}
}

func TestDirectBlobPostFromPeerThenMetadata(t *testing.T) {
	_, receiver, chID, encKey := newPairedDaemonPair(t, "http://127.0.0.1:1")
	recvDirect := httptest.NewServer(receiver.directMux())
	defer recvDirect.Close()

	blobID := "ios_upload_blob_001"
	plain := bytes.Repeat([]byte("video-frame-data-"), 4096)

	var encBuf bytes.Buffer
	if _, err := crypto.EncryptBlobStream(encKey, chID, blobID, bytes.NewReader(plain), &encBuf); err != nil {
		t.Fatalf("encrypt blob: %v", err)
	}

	// Wrong channel -> 403
	req403, _ := http.NewRequest(http.MethodPost, recvDirect.URL+"/blobs/"+blobID, bytes.NewReader(encBuf.Bytes()))
	req403.Header.Set("X-Airclipboard-Channel", "bad-channel")
	resp403, err := http.DefaultClient.Do(req403)
	if err != nil {
		t.Fatalf("POST /blobs 403: %v", err)
	}
	_ = resp403.Body.Close()
	if resp403.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403, got %d", resp403.StatusCode)
	}

	// Valid upload -> 200
	reqOK, _ := http.NewRequest(http.MethodPost, recvDirect.URL+"/blobs/"+blobID, bytes.NewReader(encBuf.Bytes()))
	reqOK.Header.Set("X-Airclipboard-Channel", chID)
	reqOK.Header.Set("X-Airclipboard-Filename", "iphone_clip.mov")
	respOK, err := http.DefaultClient.Do(reqOK)
	if err != nil {
		t.Fatalf("POST /blobs ok: %v", err)
	}
	defer respOK.Body.Close()
	if respOK.StatusCode != http.StatusOK {
		t.Fatalf("expected 200, got %d", respOK.StatusCode)
	}

	// Now metadata arrives via handleIncoming -> SavedPath must already be populated!
	metaEnv, err := crypto.EncryptPayload(encKey, chID, "ios-1", crypto.PlaintextPayload{
		Kind:     crypto.KindFile,
		Mime:     "video/quicktime",
		Filename: "iphone_clip.mov",
		ByteSize: len(plain),
		Duration: 4.2,
		BlobID:   blobID,
		LANOnly:  true,
		Sender:   "iPhone 16",
	})
	if err != nil {
		t.Fatalf("encrypt meta: %v", err)
	}
	if err := receiver.handleIncoming(encKey, chID, metaEnv, "direct"); err != nil {
		t.Fatalf("handleIncoming meta: %v", err)
	}

	recent := receiver.Recent()
	if len(recent) != 1 || recent[0].SavedPath == "" {
		t.Fatalf("expected SavedPath pre-populated from POST /blobs, got %+v", recent)
	}
	got, err := os.ReadFile(recent[0].SavedPath)
	if err != nil || !bytes.Equal(got, plain) {
		t.Fatalf("saved blob mismatch: err=%v len=%d", err, len(got))
	}
}

func TestPushFileRejectsOver1GiB(t *testing.T) {
	sender, _, _, _ := newPairedDaemonPair(t, "http://127.0.0.1:1")
	bigPath := filepath.Join(t.TempDir(), "huge.bin")
	f, err := os.Create(bigPath)
	if err != nil {
		t.Fatalf("create sparse file: %v", err)
	}
	if err := f.Truncate(crypto.MaxLANBlobBytes + 1); err != nil {
		_ = f.Close()
		t.Fatalf("truncate: %v", err)
	}
	_ = f.Close()

	sock := sender.socketMux(context.Background())
	body, _ := json.Marshal(map[string]any{"file_path": bigPath})
	rec := httptest.NewRecorder()
	sock.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/push", bytes.NewReader(body)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for >1 GiB file, got %d (%s)", rec.Code, rec.Body.String())
	}
}

func TestPushClipboardSupportsFileURLsAndWriteRecentAutoDownloadsLANBlob(t *testing.T) {
	sender, receiver, _, _ := newPairedDaemonPair(t, "")
	directSrv := httptest.NewServer(sender.directMux())
	defer directSrv.Close()
	sender.mu.Lock()
	sender.directAddr = strings.TrimPrefix(directSrv.URL, "http://")
	sender.mu.Unlock()
	receiver.mu.Lock()
	receiver.cfg.DirectEndpoints = []string{directSrv.URL}
	receiver.mu.Unlock()

	// Create a >4 MiB video file on sender and put it in sender's clipboard as a file URL.
	videoPath := filepath.Join(t.TempDir(), "demo.mp4")
	plain := bytes.Repeat([]byte("V"), crypto.MaxMediaBytes+8192)
	if err := os.WriteFile(videoPath, plain, 0o600); err != nil {
		t.Fatal(err)
	}
	senderMem := sender.clip.(*clipboard.MemoryProvider)
	if err := senderMem.WriteFileURLs([]string{videoPath}); err != nil {
		t.Fatal(err)
	}

	// Explicit PushClipboard should read the file URL and push it as a LAN blob.
	if _, err := sender.PushClipboard(context.Background()); err != nil {
		t.Fatalf("PushClipboard with file URL failed: %v", err)
	}

	sender.mu.Lock()
	env := sender.latestEnvelope
	chID := sender.channelID
	encKey := sender.encKey
	sender.mu.Unlock()
	if env == nil {
		t.Fatal("expected latestEnvelope after PushClipboard")
	}

	if err := receiver.handleIncoming(encKey, chID, *env, "direct"); err != nil {
		t.Fatalf("receiver handleIncoming: %v", err)
	}
	recent := receiver.Recent()
	if len(recent) != 1 || !recent[0].LANOnly || recent[0].SavedPath != "" {
		t.Fatalf("expected undownloaded LAN blob on receiver, got %+v", recent)
	}

	// WriteRecentContext should auto-download the LAN blob and write its path as a file URL.
	if err := receiver.WriteRecentContext(context.Background(), recent[0].ID); err != nil {
		t.Fatalf("WriteRecentContext auto-download failed: %v", err)
	}
	recvMem := receiver.clip.(*clipboard.MemoryProvider)
	gotPaths, err := recvMem.ReadFileURLs()
	if err != nil || len(gotPaths) != 1 {
		t.Fatalf("expected file URL written to receiver clipboard, got %v (err=%v)", gotPaths, err)
	}
	gotBytes, err := os.ReadFile(gotPaths[0])
	if err != nil || !bytes.Equal(gotBytes, plain) {
		t.Fatalf("downloaded blob content mismatch: err=%v len=%d", err, len(gotBytes))
	}

	// Deleting the recent item should remove the cached inbox file.
	receiver.mu.Lock()
	receiver.applyDeleteLocked(recent[0].ID)
	receiver.mu.Unlock()
	if _, err := os.Stat(gotPaths[0]); !os.IsNotExist(err) {
		t.Fatalf("expected inbox file %s to be cleaned up on delete, err=%v", gotPaths[0], err)
	}
}

func TestPushFileRejectsLargeFileWithoutDirectListener(t *testing.T) {
	sender, _, _, _ := newPairedDaemonPair(t, "http://127.0.0.1:1")
	largePath := filepath.Join(t.TempDir(), "clip.mp4")
	f, err := os.Create(largePath)
	if err != nil {
		t.Fatalf("create sparse file: %v", err)
	}
	if err := f.Truncate(crypto.MaxMediaBytes + 1024); err != nil {
		_ = f.Close()
		t.Fatalf("truncate: %v", err)
	}
	_ = f.Close()

	_, err = sender.PushFileWithMeta(context.Background(), largePath, FilePushMeta{
		Filename: "clip.mp4",
		Mime:     "video/mp4",
	})
	if err == nil {
		t.Fatalf("expected error when pushing >4 MiB file without direct listener")
	}
	if !strings.Contains(err.Error(), "LAN direct listener") {
		t.Fatalf("unexpected error: %v", err)
	}
}
