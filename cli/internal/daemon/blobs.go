package daemon

import (
	"bytes"
	"context"
	"crypto/subtle"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

// FilePushMeta carries optional metadata for pushing a file or video via PushFileWithMeta.
type FilePushMeta struct {
	Mime            string
	Filename        string
	Width           int
	Height          int
	Duration        float64
	ThumbnailBase64 string
	Batch           crypto.BatchMeta
}

func verifyChannelHeader(got, expected string) bool {
	if expected == "" || len(got) != len(expected) {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(got), []byte(expected)) == 1
}

func blobInboxDestPath(dir, blobID, filename string) (string, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", err
	}
	if strings.TrimSpace(filename) == "" {
		filename = blobID + ".bin"
	}
	safeName := sanitizeFilename(filename)
	prefix := sanitizeFilename(blobID)
	if len(prefix) > 8 {
		prefix = prefix[:8]
	}
	targetName := safeName
	if prefix != "" && prefix != "file.bin" && !strings.HasPrefix(safeName, prefix+"-") {
		targetName = prefix + "-" + safeName
	}
	cleanDir := filepath.Clean(dir)
	fullPath := filepath.Clean(filepath.Join(cleanDir, targetName))
	if !strings.HasPrefix(fullPath, cleanDir+string(filepath.Separator)) {
		return "", errors.New("resolved inbox path escapes inbox directory")
	}
	return fullPath, nil
}

func (d *Daemon) localDirectURLs() []string {
	addr := d.DirectAddr()
	if addr == "" {
		return nil
	}
	return config.DirectEndpointsForAddr(addr)
}

func (d *Daemon) lookupBlobPathLocked(blobID string) string {
	if d.blobs != nil {
		if p := d.blobs[blobID]; p != "" {
			return p
		}
	}
	for _, item := range d.recent {
		if item.BlobID == blobID && item.SavedPath != "" {
			return item.SavedPath
		}
	}
	return ""
}

func (d *Daemon) handleDirectBlobGet(w http.ResponseWriter, r *http.Request) {
	cfg, chID, encKey, _ := d.currentConfig()
	if cfg == nil {
		http.Error(w, ErrNotPaired.Error(), http.StatusConflict)
		return
	}
	if !verifyChannelHeader(r.Header.Get("X-Airclipboard-Channel"), chID) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	blobID := r.PathValue("blob_id")
	if !crypto.ValidBlobID(blobID) {
		http.Error(w, "invalid blob_id", http.StatusBadRequest)
		return
	}

	d.mu.Lock()
	localPath := d.lookupBlobPathLocked(blobID)
	d.mu.Unlock()
	if localPath == "" {
		http.Error(w, "blob not found", http.StatusNotFound)
		return
	}

	f, err := os.Open(localPath)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			http.Error(w, "blob file not found", http.StatusNotFound)
			return
		}
		http.Error(w, "failed to open blob file", http.StatusInternalServerError)
		return
	}
	defer f.Close()

	info, err := f.Stat()
	if err != nil {
		http.Error(w, "failed to stat blob file", http.StatusInternalServerError)
		return
	}
	if info.IsDir() || info.Size() <= 0 || info.Size() > crypto.MaxLANBlobBytes {
		http.Error(w, "invalid blob file size", http.StatusBadRequest)
		return
	}

	w.Header().Set("Content-Type", "application/octet-stream")
	w.Header().Set("X-Airclipboard-Plain-Size", strconv.FormatInt(info.Size(), 10))
	_, _ = crypto.EncryptBlobStream(encKey, chID, blobID, f, w)
}

func (d *Daemon) handleDirectBlobPost(w http.ResponseWriter, r *http.Request) {
	cfg, chID, encKey, _ := d.currentConfig()
	if cfg == nil {
		http.Error(w, ErrNotPaired.Error(), http.StatusConflict)
		return
	}
	if !verifyChannelHeader(r.Header.Get("X-Airclipboard-Channel"), chID) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	blobID := r.PathValue("blob_id")
	if !crypto.ValidBlobID(blobID) {
		http.Error(w, "invalid blob_id", http.StatusBadRequest)
		return
	}

	inboxDir := d.InboxDir()
	destPath, err := blobInboxDestPath(inboxDir, blobID, r.Header.Get("X-Airclipboard-Filename"))
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}

	tmpFile, err := os.CreateTemp(inboxDir, ".blob-*")
	if err != nil {
		http.Error(w, "failed to create temp file", http.StatusInternalServerError)
		return
	}
	tmpPath := tmpFile.Name()
	cleanupTmp := true
	defer func() {
		if cleanupTmp {
			_ = os.Remove(tmpPath)
		}
	}()

	n, decErr := crypto.DecryptBlobStream(encKey, chID, blobID, r.Body, tmpFile)
	closeErr := tmpFile.Close()
	if decErr != nil {
		http.Error(w, decErr.Error(), http.StatusBadRequest)
		return
	}
	if closeErr != nil {
		http.Error(w, "failed to flush blob file", http.StatusInternalServerError)
		return
	}
	if err := os.Chmod(tmpPath, 0o600); err != nil {
		http.Error(w, "failed to chmod blob file", http.StatusInternalServerError)
		return
	}
	if err := os.Rename(tmpPath, destPath); err != nil {
		http.Error(w, "failed to save blob file", http.StatusInternalServerError)
		return
	}
	cleanupTmp = false

	updatedRecent := false
	d.mu.Lock()
	if d.blobs == nil {
		d.blobs = make(map[string]string)
	}
	d.blobs[blobID] = destPath
	for i := range d.recent {
		if d.recent[i].BlobID == blobID && d.recent[i].SavedPath == "" {
			d.recent[i].SavedPath = destPath
			if d.recent[i].ByteSize == 0 {
				d.recent[i].ByteSize = int(n)
			}
			updatedRecent = true
		}
	}
	d.mu.Unlock()
	if updatedRecent {
		d.emit(Event{Type: "history_changed", Route: "direct"})
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]any{
		"ok":        true,
		"blob_id":   blobID,
		"byte_size": n,
	})
}

func (d *Daemon) DownloadRecentBlob(ctx context.Context, id string) (savedPath string, byteSize int64, err error) {
	cfg, chID, encKey, _ := d.currentConfig()
	if cfg == nil {
		return "", 0, ErrNotPaired
	}

	d.mu.Lock()
	var target RecentPayload
	found := false
	for _, item := range d.recent {
		if item.ID == id {
			target = item
			found = true
			break
		}
	}
	existingBlobPath := ""
	if found && target.BlobID != "" && d.blobs != nil {
		existingBlobPath = d.blobs[target.BlobID]
	}
	d.mu.Unlock()

	if !found {
		return "", 0, ErrRecentNotFound
	}
	if target.BlobID == "" {
		return "", 0, fmt.Errorf("%w: recent item is not a LAN blob", ErrInvalidConfig)
	}

	// Already on disk?
	for _, cand := range []string{target.SavedPath, existingBlobPath} {
		if cand == "" {
			continue
		}
		if info, statErr := os.Stat(cand); statErr == nil && !info.IsDir() && info.Size() > 0 {
			if target.SavedPath != cand {
				d.mu.Lock()
				for i := range d.recent {
					if d.recent[i].ID == id {
						d.recent[i].SavedPath = cand
						break
					}
				}
				d.mu.Unlock()
				d.emit(Event{Type: "history_changed", Route: "direct"})
			}
			return cand, info.Size(), nil
		}
	}

	// Build deduplicated candidate direct endpoint list.
	seen := make(map[string]struct{}, len(target.DirectURLs)+len(cfg.DirectEndpoints))
	endpoints := make([]string, 0, len(target.DirectURLs)+len(cfg.DirectEndpoints))
	for _, ep := range append(append([]string(nil), target.DirectURLs...), cfg.DirectEndpoints...) {
		trimmed := strings.TrimRight(strings.TrimSpace(ep), "/")
		if trimmed == "" {
			continue
		}
		if _, dup := seen[trimmed]; dup {
			continue
		}
		seen[trimmed] = struct{}{}
		endpoints = append(endpoints, trimmed)
	}
	if len(endpoints) == 0 {
		return "", 0, errors.New("no direct endpoints available for LAN blob")
	}

	httpClient := &http.Client{
		Transport: &http.Transport{
			DialContext:           (&net.Dialer{Timeout: 5 * time.Second, KeepAlive: 30 * time.Second}).DialContext,
			ResponseHeaderTimeout: 10 * time.Second,
			IdleConnTimeout:       30 * time.Second,
		},
	}

	inboxDir := d.InboxDir()
	destPath, err := blobInboxDestPath(inboxDir, target.BlobID, target.Filename)
	if err != nil {
		return "", 0, err
	}

	var lastErr error
	for _, ep := range endpoints {
		req, reqErr := http.NewRequestWithContext(ctx, http.MethodGet, ep+"/blobs/"+target.BlobID, nil)
		if reqErr != nil {
			lastErr = reqErr
			continue
		}
		req.Header.Set("X-Airclipboard-Channel", chID)

		resp, doErr := httpClient.Do(req)
		if doErr != nil {
			lastErr = doErr
			continue
		}
		if resp.StatusCode != http.StatusOK {
			_ = resp.Body.Close()
			lastErr = fmt.Errorf("%s returned HTTP %d", ep, resp.StatusCode)
			continue
		}

		tmpFile, tmpErr := os.CreateTemp(inboxDir, ".blob-*")
		if tmpErr != nil {
			_ = resp.Body.Close()
			return "", 0, tmpErr
		}
		tmpPath := tmpFile.Name()
		n, decErr := crypto.DecryptBlobStream(encKey, chID, target.BlobID, resp.Body, tmpFile)
		_ = resp.Body.Close()
		closeErr := tmpFile.Close()

		if decErr != nil {
			_ = os.Remove(tmpPath)
			lastErr = decErr
			continue
		}
		if closeErr != nil {
			_ = os.Remove(tmpPath)
			lastErr = closeErr
			continue
		}
		if err := os.Chmod(tmpPath, 0o600); err != nil {
			_ = os.Remove(tmpPath)
			return "", 0, err
		}
		if err := os.Rename(tmpPath, destPath); err != nil {
			_ = os.Remove(tmpPath)
			return "", 0, err
		}

		d.mu.Lock()
		if d.blobs == nil {
			d.blobs = make(map[string]string)
		}
		d.blobs[target.BlobID] = destPath
		for i := range d.recent {
			if d.recent[i].ID == id {
				d.recent[i].SavedPath = destPath
				if d.recent[i].ByteSize == 0 {
					d.recent[i].ByteSize = int(n)
				}
				break
			}
		}
		d.mu.Unlock()
		d.emit(Event{Type: "history_changed", Route: "direct"})
		return destPath, n, nil
	}
	if lastErr == nil {
		lastErr = errors.New("failed to download LAN blob")
	}
	return "", 0, lastErr
}

func detectFileMime(path string) string {
	f, err := os.Open(path)
	if err != nil {
		return "application/octet-stream"
	}
	defer f.Close()
	var buf [512]byte
	n, _ := io.ReadFull(f, buf[:])
	if n == 0 {
		return "application/octet-stream"
	}
	return http.DetectContentType(buf[:n])
}

func sanitizeThumbnailBase64(b64 string) string {
	b64 = strings.TrimSpace(b64)
	if b64 == "" {
		return ""
	}
	raw, err := base64.StdEncoding.DecodeString(b64)
	if err != nil {
		raw, err = base64.RawStdEncoding.DecodeString(b64)
	}
	if err != nil || len(raw) == 0 || len(raw) > crypto.MaxThumbnailBytes {
		return ""
	}
	return base64.StdEncoding.EncodeToString(raw)
}

// PushFileWithMeta pushes a local file. Files <= 4 MiB are sent inline (image/* as image,
// others as file). Files > 4 MiB and <= 1 GiB are registered zero-copy in the LAN blob
// registry and broadcast as metadata-only lan_only envelopes.
func (d *Daemon) PushFileWithMeta(ctx context.Context, path string, meta FilePushMeta) (transport.PushResult, error) {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return transport.PushResult{}, ErrNotPaired
	}
	info, err := os.Stat(path)
	if err != nil {
		return transport.PushResult{}, fmt.Errorf("%w: %v", ErrInvalidConfig, err)
	}
	if info.IsDir() {
		return transport.PushResult{}, fmt.Errorf("%w: cannot push a directory", ErrInvalidConfig)
	}
	if info.Size() <= 0 {
		return transport.PushResult{}, fmt.Errorf("%w: file is empty", ErrInvalidConfig)
	}
	if info.Size() > crypto.MaxLANBlobBytes {
		return transport.PushResult{}, fmt.Errorf("%w: file exceeds %d bytes limit", ErrInvalidConfig, crypto.MaxLANBlobBytes)
	}

	filename := strings.TrimSpace(meta.Filename)
	if filename == "" {
		filename = filepath.Base(path)
	}

	if info.Size() <= crypto.MaxMediaBytes {
		data, err := os.ReadFile(path)
		if err != nil {
			return transport.PushResult{}, err
		}
		mime := strings.TrimSpace(meta.Mime)
		if mime == "" {
			mime = http.DetectContentType(data)
		}
		if strings.HasPrefix(mime, "image/") {
			width, height := meta.Width, meta.Height
			if width == 0 || height == 0 {
				if imgCfg, _, cfgErr := image.DecodeConfig(bytes.NewReader(data)); cfgErr == nil {
					width = imgCfg.Width
					height = imgCfg.Height
				}
			}
			return d.PushImageWithBatch(ctx, data, mime, filename, width, height, meta.Batch)
		}
		return d.PushMediaWithBatch(ctx, crypto.KindFile, mime, filename, data, meta.Width, meta.Height, meta.Batch)
	}

	// 4 MiB < size <= 1 GiB: LAN Direct metadata-only broadcast (zero copy).
	mime := strings.TrimSpace(meta.Mime)
	if mime == "" {
		mime = detectFileMime(path)
	}
	thumbB64 := sanitizeThumbnailBase64(meta.ThumbnailBase64)

	blobIDBytes, err := crypto.RandomBytes(16)
	if err != nil {
		return transport.PushResult{}, err
	}
	blobID := crypto.EncodeB64URL(blobIDBytes)
	if d.DirectAddr() == "" {
		return transport.PushResult{}, fmt.Errorf("%w: LAN direct listener is unavailable for files over 4 MB", ErrInvalidConfig)
	}
	directURLs := d.localDirectURLs()
	nowUnix := time.Now().UTC().Unix()

	payload := crypto.PlaintextPayload{
		Kind:       crypto.KindFile,
		Mime:       mime,
		Filename:   filename,
		ByteSize:   int(info.Size()),
		Width:      meta.Width,
		Height:     meta.Height,
		Duration:   meta.Duration,
		Thumbnail:  thumbB64,
		BlobID:     blobID,
		LANOnly:    true,
		DirectURLs: directURLs,
		BatchID:    meta.Batch.ID,
		BatchIndex: meta.Batch.Index,
		BatchTotal: meta.Batch.Total,
		Sender:     cfg.DeviceName,
		TS:         nowUnix,
	}
	env, err := crypto.EncryptPayload(encKey, chID, cfg.SenderID, payload)
	if err != nil {
		return transport.PushResult{}, err
	}
	d.markSeen(env.ID)

	d.mu.Lock()
	if d.blobs == nil {
		d.blobs = make(map[string]string)
	}
	d.blobs[blobID] = path
	envCopy := env
	d.latestEnvelope = &envCopy
	d.mu.Unlock()

	res, err := client.Push(ctx, chID, env)
	if err != nil {
		if cfg.RelayURL == "" && d.DirectAddr() != "" {
			res = transport.PushResult{Route: "direct"}
			err = nil
		} else {
			d.mu.Lock()
			delete(d.blobs, blobID)
			d.mu.Unlock()
			return res, err
		}
	}

	res = d.finalizePushDelivery(res)
	d.mu.Lock()
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = cfg.DeviceName
	d.lastRoute = res.Route
	envForHist := env
	d.recordRecentLocked(RecentPayload{
		ID:         env.ID,
		Kind:       crypto.KindFile,
		Mime:       mime,
		Filename:   filename,
		ByteSize:   int(info.Size()),
		Width:      meta.Width,
		Height:     meta.Height,
		Duration:   meta.Duration,
		Thumbnail:  thumbB64,
		BlobID:     blobID,
		LANOnly:    true,
		DirectURLs: directURLs,
		BatchID:    meta.Batch.ID,
		BatchIndex: meta.Batch.Index,
		BatchTotal: meta.Batch.Total,
		SavedPath:  path,
		Sender:     cfg.DeviceName,
		Direction:  "sent",
		Route:      res.Route,
		Queued:     res.Queued,
		TS:         nowUnix,
	}, &envForHist)
	d.mu.Unlock()
	d.wsHub.BroadcastEnvelope(env)
	d.emit(Event{
		Type:           "clipboard_sent",
		Sender:         cfg.DeviceName,
		Route:          res.Route,
		DeliveredCount: res.DeliveredCount,
		Queued:         res.Queued,
		BatchID:        meta.Batch.ID,
		BatchIndex:     meta.Batch.Index,
		BatchTotal:     meta.Batch.Total,
	})
	return res, nil
}

func (d *Daemon) recentFromLANBlobLocked(envID string, payload crypto.PlaintextPayload, route string, ts int64) RecentPayload {
	savedPath := ""
	if d.blobs != nil && payload.BlobID != "" {
		savedPath = d.blobs[payload.BlobID]
	}
	return RecentPayload{
		ID:         envID,
		Kind:       payload.EffectiveKind(),
		Mime:       payload.Mime,
		Filename:   payload.Filename,
		ByteSize:   payload.ByteSize,
		Width:      payload.Width,
		Height:     payload.Height,
		Duration:   payload.Duration,
		Thumbnail:  payload.Thumbnail,
		BlobID:     payload.BlobID,
		LANOnly:    true,
		DirectURLs: payload.DirectURLs,
		BatchID:    payload.BatchID,
		BatchIndex: payload.BatchIndex,
		BatchTotal: payload.BatchTotal,
		SavedPath:  savedPath,
		Sender:     payload.Sender,
		Direction:  "received",
		Route:      route,
		TS:         ts,
	}
}
