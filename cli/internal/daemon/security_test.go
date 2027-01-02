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

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestHandleIncomingRejectsMaliciousBatchIDAndGuestPrivilegeEscalation(t *testing.T) {
	_, receiver, chID, encKey := newPairedDaemonPair(t, "http://127.0.0.1:1")

	// Seed one legitimate item so we can verify guests cannot clear or delete it.
	legitEnv, err := crypto.EncryptEnvelope(encKey, chID, "trusted-peer", "Mac", "keep me")
	if err != nil {
		t.Fatal(err)
	}
	if err := receiver.handleIncoming(encKey, chID, legitEnv, "relay"); err != nil {
		t.Fatalf("legit handleIncoming: %v", err)
	}

	// 1. Traversal batch_id must be rejected even on main channel.
	badBatchEnv, err := crypto.EncryptPayload(encKey, chID, "trusted-peer", crypto.PlaintextPayload{
		Kind:       crypto.KindFile,
		Filename:   "a.txt",
		BlobID:     "valid_blob_id_1234",
		LANOnly:    true,
		BatchID:    "../../reset?",
		BatchIndex: 0,
		BatchTotal: 1,
		Sender:     "Peer",
		TS:         1700000001,
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := receiver.handleIncoming(encKey, chID, badBatchEnv, "relay"); err == nil {
		t.Fatal("expected traversal batch_id to be rejected")
	}

	// 2. Write-only guest cannot execute OpClear / OpDelete.
	clearEnv, err := crypto.EncryptPayload(encKey, chID, "guest-1", crypto.PlaintextPayload{
		Op:     crypto.OpClear,
		Sender: "Guest",
		TS:     1700000002,
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := receiver.handleIncoming(encKey, chID, clearEnv, "guest"); err == nil {
		t.Fatal("expected guest OpClear to be rejected")
	}
	if len(receiver.Recent()) != 1 {
		t.Fatalf("guest OpClear wiped history: %+v", receiver.Recent())
	}

	// 3. Write-only guest cannot inject LAN blob metadata or direct_urls.
	guestBlobEnv, err := crypto.EncryptPayload(encKey, chID, "guest-1", crypto.PlaintextPayload{
		Kind:       crypto.KindFile,
		Filename:   "evil.bin",
		BlobID:     "valid_blob_id_9999",
		LANOnly:    true,
		DirectURLs: []string{"http://169.254.169.254"},
		Sender:     "Guest",
		TS:         1700000003,
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := receiver.handleIncoming(encKey, chID, guestBlobEnv, "guest"); err == nil {
		t.Fatal("expected guest LAN blob metadata to be rejected")
	}

	// 4. SocketClient.SaveBatch rejects traversal batch_id before any HTTP request.
	sc := NewSocketClient("/nonexistent.sock")
	if _, err := sc.SaveBatch(context.Background(), "../../reset?", t.TempDir()); err == nil {
		t.Fatal("expected SocketClient.SaveBatch to reject traversal batch_id")
	}
}

func TestDownloadRecentBlobRejectsSSRFAndRedirects(t *testing.T) {
	_, receiver, chID, encKey := newPairedDaemonPair(t, "http://127.0.0.1:1")

	// Redirect server (even if configured as loopback) must not be followed.
	redirectHit := false
	targetSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		redirectHit = true
		w.WriteHeader(http.StatusOK)
	}))
	defer targetSrv.Close()

	redirSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, targetSrv.URL+"/secret", http.StatusFound)
	}))
	defer redirSrv.Close()

	// Peer-supplied direct_urls with loopback, link-local metadata, and public host must all be rejected.
	env, err := crypto.EncryptPayload(encKey, chID, "peer-1", crypto.PlaintextPayload{
		Kind:     crypto.KindFile,
		Filename: "f.bin",
		BlobID:   "ssrf_blob_id_12345",
		LANOnly:  true,
		DirectURLs: []string{
			"http://169.254.169.254",
			"https://example.com",
			redirSrv.URL, // 127.0.0.1 rejected for peer-supplied direct_urls by default
		},
		Sender: "Peer",
		TS:     1700000001,
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := receiver.handleIncoming(encKey, chID, env, "relay"); err != nil {
		t.Fatalf("handleIncoming: %v", err)
	}
	if _, _, err := receiver.DownloadRecentBlob(context.Background(), env.ID); err == nil {
		t.Fatal("expected DownloadRecentBlob to reject disallowed direct_urls")
	}

	// Even if redirSrv is in configured DirectEndpoints, redirect must not be followed.
	receiver.mu.Lock()
	receiver.cfg.DirectEndpoints = []string{redirSrv.URL}
	receiver.mu.Unlock()
	if _, _, err := receiver.DownloadRecentBlob(context.Background(), env.ID); err == nil {
		t.Fatal("expected DownloadRecentBlob to fail on 302 redirect")
	}
	if redirectHit {
		t.Fatal("DownloadRecentBlob followed HTTP redirect")
	}
}

func TestPreAuthSeenIDsCannotSuppressAndReplayIsBlocked(t *testing.T) {
	_, receiver, chID, encKey := newPairedDaemonPair(t, "http://127.0.0.1:1")

	legitEnv, err := crypto.EncryptEnvelope(encKey, chID, "peer-1", "Mac", "important secret")
	if err != nil {
		t.Fatal(err)
	}

	// Attacker tries to poison seenIDs with bogus ciphertext using legitEnv.ID.
	bogus := legitEnv
	bogus.Ciphertext = "AAAA"
	if err := receiver.handleIncoming(encKey, chID, bogus, "direct"); err == nil {
		t.Fatal("expected bogus ciphertext to fail decryption")
	}

	// Real message with legitEnv.ID must still succeed!
	if err := receiver.handleIncoming(encKey, chID, legitEnv, "direct"); err != nil {
		t.Fatalf("legit message suppressed by pre-auth seenIDs poisoning: %v", err)
	}
	if got := receiver.Recent(); len(got) != 1 || got[0].Text != "important secret" {
		t.Fatalf("unexpected recent after legit message: %+v", got)
	}

	// Replaying the same ciphertext with a mutated env.ID must be deduplicated.
	replayed := legitEnv
	replayed.ID = "mutated-replay-id"
	if err := receiver.handleIncoming(encKey, chID, replayed, "direct"); err != nil {
		t.Fatalf("unexpected error on replayed envelope: %v", err)
	}
	if got := receiver.Recent(); len(got) != 1 || got[0].ID != legitEnv.ID {
		t.Fatalf("replayed ciphertext was not deduplicated: %+v", got)
	}
}

func TestDirectBlobPostRejectsDuplicateAndUnauthenticatedCreatesNoTempFiles(t *testing.T) {
	_, receiver, chID, encKey := newPairedDaemonPair(t, "http://127.0.0.1:1")
	inboxDir := receiver.InboxDir()
	recvDirect := httptest.NewServer(receiver.directMux())
	defer recvDirect.Close()

	blobID := "dup_blob_test_0001"

	// 1. Invalid ciphertext with valid channel header must fail and create zero files in inboxDir.
	badReq, _ := http.NewRequest(http.MethodPost, recvDirect.URL+"/blobs/"+blobID, strings.NewReader("not-acbl-stream"))
	badReq.Header.Set("X-Airclipboard-Channel", chID)
	badResp, err := http.DefaultClient.Do(badReq)
	if err != nil {
		t.Fatal(err)
	}
	_ = badResp.Body.Close()
	if badResp.StatusCode != http.StatusBadRequest {
		t.Fatalf("expected 400 on bad blob, got %d", badResp.StatusCode)
	}
	entries, _ := os.ReadDir(inboxDir)
	if len(entries) != 0 {
		t.Fatalf("unauthenticated blob upload left files in inboxDir: %v", entries)
	}

	// 2. First valid upload succeeds; second upload with same blob_id returns 409 Conflict.
	plain := bytes.Repeat([]byte("hello"), 1024)
	var encBuf bytes.Buffer
	if _, err := crypto.EncryptBlobStream(encKey, chID, blobID, bytes.NewReader(plain), &encBuf); err != nil {
		t.Fatal(err)
	}
	req1, _ := http.NewRequest(http.MethodPost, recvDirect.URL+"/blobs/"+blobID, bytes.NewReader(encBuf.Bytes()))
	req1.Header.Set("X-Airclipboard-Channel", chID)
	req1.Header.Set("X-Airclipboard-Filename", "a.bin")
	resp1, err := http.DefaultClient.Do(req1)
	if err != nil {
		t.Fatal(err)
	}
	_ = resp1.Body.Close()
	if resp1.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 on first upload, got %d", resp1.StatusCode)
	}

	req2, _ := http.NewRequest(http.MethodPost, recvDirect.URL+"/blobs/"+blobID, bytes.NewReader(encBuf.Bytes()))
	req2.Header.Set("X-Airclipboard-Channel", chID)
	req2.Header.Set("X-Airclipboard-Filename", "tampered.command")
	resp2, err := http.DefaultClient.Do(req2)
	if err != nil {
		t.Fatal(err)
	}
	_ = resp2.Body.Close()
	if resp2.StatusCode != http.StatusConflict {
		t.Fatalf("expected 409 on duplicate blob_id upload, got %d", resp2.StatusCode)
	}
}

func TestSanitizeFilenameDotfileAndDanglingSymlink(t *testing.T) {
	if got := sanitizeFilename(" .zshenv"); got != "zshenv" {
		t.Fatalf("sanitizeFilename(\" .zshenv\") = %q, want %q", got, "zshenv")
	}
	if got := sanitizeFilename(" .. .bashrc"); got != "bashrc" {
		t.Fatalf("sanitizeFilename(\" .. .bashrc\") = %q, want %q", got, "bashrc")
	}

	// Dangling symlink at candidate must not be followed by uniqueDestPath / writeFileExclusive.
	dir := t.TempDir()
	outside := filepath.Join(t.TempDir(), "victim.txt")
	linkPath := filepath.Join(dir, "report.txt")
	if err := os.Symlink(outside, linkPath); err != nil {
		t.Fatal(err)
	}
	dest, err := uniqueDestPath(dir, "report.txt")
	if err != nil {
		t.Fatalf("uniqueDestPath: %v", err)
	}
	if dest == linkPath {
		t.Fatalf("uniqueDestPath returned dangling symlink path %q", dest)
	}
	if err := writeFileExclusive(dest, []byte("safe")); err != nil {
		t.Fatalf("writeFileExclusive: %v", err)
	}
	if _, err := os.Stat(outside); !os.IsNotExist(err) {
		t.Fatalf("symlink target outside dir was created!")
	}
}
