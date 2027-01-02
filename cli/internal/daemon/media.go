package daemon

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"image"
	_ "image/gif"
	"image/jpeg"
	_ "image/png"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

const targetImageBytes = 3 * 1024 * 1024 // 3 MiB auto-compression target (matches iOS)

var errImageTooLarge = errors.New("image exceeds 4 MiB limit")

// PrepareImageForSend inspects dimensions and, when data exceeds 3 MiB,
// re-encodes as JPEG with descending quality to fit within the 4 MiB protocol cap.
func PrepareImageForSend(data []byte, mime string) (out []byte, outMime string, width, height int, err error) {
	if len(data) == 0 {
		return nil, "", 0, 0, errors.New("image is empty")
	}
	if mime == "" {
		mime = http.DetectContentType(data)
		if !strings.HasPrefix(mime, "image/") {
			mime = "image/png"
		}
	}
	if cfg, _, cfgErr := image.DecodeConfig(bytes.NewReader(data)); cfgErr == nil {
		if !clipboard.ImageDimensionsSafe(cfg.Width, cfg.Height) {
			return nil, "", cfg.Width, cfg.Height, errors.New("image dimensions exceed safe limit")
		}
		width = cfg.Width
		height = cfg.Height
	}
	if len(data) <= targetImageBytes {
		return data, mime, width, height, nil
	}

	img, _, decErr := image.Decode(bytes.NewReader(data))
	if decErr != nil {
		if len(data) <= crypto.MaxMediaBytes {
			return data, mime, width, height, nil
		}
		return nil, "", width, height, errImageTooLarge
	}
	bounds := img.Bounds()
	width = bounds.Dx()
	height = bounds.Dy()

	for _, q := range []int{85, 70, 50} {
		var buf bytes.Buffer
		if err := jpeg.Encode(&buf, img, &jpeg.Options{Quality: q}); err == nil && buf.Len() <= targetImageBytes {
			return buf.Bytes(), "image/jpeg", width, height, nil
		}
	}
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, img, &jpeg.Options{Quality: 35}); err == nil && buf.Len() <= crypto.MaxMediaBytes {
		return buf.Bytes(), "image/jpeg", width, height, nil
	}
	return nil, "", width, height, errImageTooLarge
}

func (d *Daemon) inboxDirLocked() string {
	if d.inboxDir != "" {
		return d.inboxDir
	}
	if cacheDir, err := os.UserCacheDir(); err == nil && cacheDir != "" {
		return filepath.Join(cacheDir, "airclipboard", "inbox")
	}
	return filepath.Join(os.TempDir(), fmt.Sprintf("airclipboard-inbox-%d", os.Getuid()))
}

// InboxDir returns the disk-backed cache directory where incoming file payloads
// and downloaded LAN blobs are saved (e.g. ~/.cache/airclipboard/inbox on Linux,
// ~/Library/Caches/airclipboard/inbox on macOS).
func (d *Daemon) InboxDir() string {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.inboxDirLocked()
}

// SetInboxDir overrides the incoming file inbox directory (primarily for tests).
func (d *Daemon) SetInboxDir(dir string) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.inboxDir = dir
}

func (d *Daemon) mediaCacheDirLocked() string {
	if d.mediaCacheDir != "" {
		return d.mediaCacheDir
	}
	if rt := os.Getenv("XDG_RUNTIME_DIR"); rt != "" {
		return filepath.Join(rt, "airclipboard", "media")
	}
	return filepath.Join(os.TempDir(), fmt.Sprintf("airclipboard-media-%d", os.Getuid()))
}

// MediaCacheDir returns the private runtime directory used to cache image
// previews for local UI clients (e.g. Omarchy Shell). Uses $XDG_RUNTIME_DIR
// (tmpfs) when available so images stay off persistent disk.
func (d *Daemon) MediaCacheDir() string {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.mediaCacheDirLocked()
}

// SetMediaCacheDir overrides the runtime image cache directory (primarily for tests).
func (d *Daemon) SetMediaCacheDir(dir string) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.mediaCacheDir = dir
}

func extForMime(mime string) string {
	switch strings.ToLower(strings.TrimSpace(mime)) {
	case "image/png":
		return ".png"
	case "image/jpeg", "image/jpg":
		return ".jpg"
	case "image/gif":
		return ".gif"
	case "image/webp":
		return ".webp"
	default:
		return ".bin"
	}
}

func saveMediaCacheFile(dir, envID, mime string, data []byte) (string, error) {
	if len(data) == 0 {
		return "", nil
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", err
	}
	base := sanitizeFilename(envID)
	if base == "" || base == "file.bin" {
		base = fmt.Sprintf("img-%d", time.Now().UnixNano())
	}
	cleanDir := filepath.Clean(dir)
	fullPath := filepath.Clean(filepath.Join(cleanDir, base+extForMime(mime)))
	if !strings.HasPrefix(fullPath, cleanDir+string(filepath.Separator)) {
		return "", errors.New("resolved cache path escapes media cache directory")
	}
	if err := os.WriteFile(fullPath, data, 0o600); err != nil {
		return "", err
	}
	return fullPath, nil
}

func (d *Daemon) removeMediaCacheFileLocked(path string) {
	if path == "" {
		return
	}
	cacheDir := filepath.Clean(d.mediaCacheDirLocked())
	clean := filepath.Clean(path)
	if strings.HasPrefix(clean, cacheDir+string(filepath.Separator)) {
		_ = os.Remove(clean)
	}
}

func (d *Daemon) removeInboxFileLocked(path string) {
	if path == "" {
		return
	}
	inboxDir := filepath.Clean(d.inboxDirLocked())
	clean := filepath.Clean(path)
	if strings.HasPrefix(clean, inboxDir+string(filepath.Separator)) {
		_ = os.Remove(clean)
	}
}

func (d *Daemon) removeCachedPayloadFileLocked(path string) {
	d.removeMediaCacheFileLocked(path)
	d.removeInboxFileLocked(path)
}

func (d *Daemon) removeMediaCacheFile(path string) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.removeMediaCacheFileLocked(path)
}

func (d *Daemon) recordLastImageHashLocked(raw []byte, mime string) {
	if len(raw) == 0 {
		return
	}
	h1 := clipboard.HashBytes(raw)
	h2 := h1
	if norm, _ := clipboard.NormalizeImageToPNG(raw, mime); len(norm) > 0 {
		h2 = clipboard.HashBytes(norm)
	}
	d.lastImageHashes = [2]string{h1, h2}
}

func (d *Daemon) isLastImageHashLocked(hash string) bool {
	if hash == "" {
		return false
	}
	return hash == d.lastImageHashes[0] || hash == d.lastImageHashes[1]
}

func sanitizeFilename(name string) string {
	// Normalize both forward and backslashes so Windows-origin paths can't traverse on Unix.
	normalized := strings.ReplaceAll(name, "\\", "/")
	base := filepath.Base(normalized)
	base = strings.ReplaceAll(base, "\x00", "")
	// Loop trimming whitespace and leading dots so inputs like " .zshenv" cannot
	// survive as hidden dotfiles.
	for {
		next := strings.TrimLeft(strings.TrimSpace(base), ".")
		if next == base {
			break
		}
		base = next
	}
	if base == "" || base == "." || base == ".." || base == "/" {
		return "file.bin"
	}
	var b strings.Builder
	b.Grow(len(base))
	for _, r := range base {
		switch {
		case r == '/' || r == '\\' || r < 0x20 || r == 0x7f:
			b.WriteByte('_')
		default:
			b.WriteRune(r)
		}
	}
	cleaned := strings.TrimLeft(strings.TrimSpace(b.String()), ".")
	if cleaned == "" || cleaned == "." || cleaned == ".." {
		return "file.bin"
	}
	if len(cleaned) > 128 {
		ext := filepath.Ext(cleaned)
		if len(ext) > 16 {
			ext = ""
		}
		maxStemBytes := 128 - len(ext)
		stem := strings.TrimSuffix(cleaned, ext)
		var out strings.Builder
		for _, r := range stem {
			if out.Len()+len(string(r)) > maxStemBytes {
				break
			}
			out.WriteRune(r)
		}
		cleaned = out.String() + ext
	}
	return cleaned
}

func saveInboxFile(dir, envID, filename string, data []byte) (string, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", err
	}
	safeName := sanitizeFilename(filename)
	prefix := sanitizeFilename(envID)
	if len(prefix) > 8 {
		prefix = prefix[:8]
	}
	targetName := safeName
	if prefix != "" && prefix != "file.bin" {
		targetName = prefix + "-" + safeName
	}
	cleanDir := filepath.Clean(dir)
	fullPath := filepath.Clean(filepath.Join(cleanDir, targetName))
	if !strings.HasPrefix(fullPath, cleanDir+string(filepath.Separator)) {
		return "", errors.New("resolved inbox path escapes inbox directory")
	}
	if err := os.WriteFile(fullPath, data, 0o600); err != nil {
		return "", err
	}
	return fullPath, nil
}

func (d *Daemon) applyIncomingMedia(payload crypto.PlaintextPayload, envID string, autoWrite bool) (savedPath string, byteSize, width, height int, err error) {
	raw, err := payload.DecodeMediaData()
	if err != nil {
		return "", 0, 0, 0, err
	}
	byteSize = len(raw)
	width = payload.Width
	height = payload.Height

	switch payload.EffectiveKind() {
	case crypto.KindImage:
		mime := payload.Mime
		if mime == "" {
			mime = "image/png"
		}
		if width == 0 || height == 0 {
			if cfg, _, cfgErr := image.DecodeConfig(bytes.NewReader(raw)); cfgErr == nil {
				width = cfg.Width
				height = cfg.Height
				if clipboard.ParseEXIFOrientation(raw) >= 5 {
					width, height = height, width
				}
			}
		}
		if cached, cacheErr := saveMediaCacheFile(d.MediaCacheDir(), envID, mime, raw); cacheErr == nil {
			savedPath = cached
		}
		if autoWrite {
			if imgClip, ok := d.clip.(clipboard.ImageProvider); ok {
				d.mu.Lock()
				d.recordLastImageHashLocked(raw, mime)
				d.mu.Unlock()
				if writeErr := imgClip.WriteImage(raw, mime); writeErr != nil {
					fmt.Fprintf(os.Stderr, "[warn] clipboard image write failed: %v\n", writeErr)
				}
			}
		}
		return savedPath, byteSize, width, height, nil
	case crypto.KindFile:
		name := payload.Filename
		if name == "" {
			name = "file.bin"
		}
		saved, err := saveInboxFile(d.InboxDir(), envID, name, raw)
		if err != nil {
			return "", byteSize, 0, 0, err
		}
		return saved, byteSize, 0, 0, nil
	default:
		return "", byteSize, 0, 0, fmt.Errorf("unsupported media kind: %s", payload.Kind)
	}
}

// PushClipboard reads the current system clipboard (text, then file URLs, then image)
// and broadcasts it to the active group.
func (d *Daemon) PushClipboard(ctx context.Context) (transport.PushResult, error) {
	cfg, _, _, _ := d.currentConfig()
	if cfg == nil {
		return transport.PushResult{}, ErrNotPaired
	}
	text, err := d.clip.Read()
	if err != nil {
		if errors.Is(err, clipboard.ErrConcealed) {
			return transport.PushResult{}, err
		}
	} else if text != "" {
		return d.PushText(ctx, text)
	}

	if fileClip, ok := d.clip.(clipboard.FileURLsProvider); ok {
		if paths, fileErr := fileClip.ReadFileURLs(); fileErr == nil && len(paths) > 0 {
			if len(paths) == 1 {
				return d.PushFile(ctx, paths[0])
			}
			batchRes, batchErr := d.PushBatch(ctx, paths)
			if batchErr != nil {
				return transport.PushResult{}, batchErr
			}
			route := "direct"
			if len(batchRes.Sent) > 0 && batchRes.Sent[0].Route != "" {
				route = batchRes.Sent[0].Route
			}
			return transport.PushResult{
				Route:          route,
				DeliveredCount: batchRes.DeliveredCount,
				Queued:         batchRes.Queued,
			}, nil
		} else if errors.Is(fileErr, clipboard.ErrConcealed) {
			return transport.PushResult{}, fileErr
		}
	}

	if imgClip, ok := d.clip.(clipboard.ImageProvider); ok {
		if raw, mime, imgErr := imgClip.ReadImage(); imgErr == nil && len(raw) > 0 {
			prepared, outMime, w, h, prepErr := PrepareImageForSend(raw, mime)
			if prepErr != nil {
				return transport.PushResult{}, prepErr
			}
			d.mu.Lock()
			d.recordLastImageHashLocked(raw, mime)
			d.mu.Unlock()
			return d.PushImage(ctx, prepared, outMime, "", w, h)
		}
	}
	if err != nil {
		return transport.PushResult{}, err
	}
	return transport.PushResult{}, errors.New("clipboard is empty")
}

func (d *Daemon) PushImage(ctx context.Context, data []byte, mime, filename string, width, height int) (transport.PushResult, error) {
	return d.PushImageWithBatch(ctx, data, mime, filename, width, height, crypto.BatchMeta{})
}

func (d *Daemon) PushImageWithBatch(ctx context.Context, data []byte, mime, filename string, width, height int, batch crypto.BatchMeta) (transport.PushResult, error) {
	if mime == "" {
		mime = "image/png"
	}
	return d.PushMediaWithBatch(ctx, crypto.KindImage, mime, filename, data, width, height, batch)
}

func (d *Daemon) PushFile(ctx context.Context, path string) (transport.PushResult, error) {
	return d.PushFileWithMeta(ctx, path, FilePushMeta{})
}

func (d *Daemon) PushMedia(ctx context.Context, kind, mime, filename string, data []byte, width, height int) (transport.PushResult, error) {
	return d.PushMediaWithBatch(ctx, kind, mime, filename, data, width, height, crypto.BatchMeta{})
}

func (d *Daemon) PushMediaWithBatch(ctx context.Context, kind, mime, filename string, data []byte, width, height int, batch crypto.BatchMeta) (transport.PushResult, error) {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return transport.PushResult{}, ErrNotPaired
	}
	env, err := crypto.EncryptMediaEnvelopeWithBatch(encKey, chID, cfg.SenderID, cfg.DeviceName, kind, mime, filename, data, width, height, batch)
	if err != nil {
		return transport.PushResult{}, err
	}
	d.markSeen(env.ID)

	var savedPath string
	if kind == crypto.KindImage {
		if cached, cacheErr := saveMediaCacheFile(d.MediaCacheDir(), env.ID, mime, data); cacheErr == nil {
			savedPath = cached
		}
	}

	d.mu.Lock()
	envCopy := env
	d.latestEnvelope = &envCopy
	d.mu.Unlock()

	res, err := client.Push(ctx, chID, env)
	if err != nil {
		if cfg.RelayURL == "" && d.DirectAddr() != "" {
			res = transport.PushResult{Route: "direct"}
			err = nil
		} else {
			d.removeMediaCacheFile(savedPath)
			return res, err
		}
	}
	res = d.finalizePushDelivery(res)
	nowUnix := time.Now().UTC().Unix()
	d.mu.Lock()
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = cfg.DeviceName
	d.lastRoute = res.Route
	envForHist := env
	d.recordRecentLocked(RecentPayload{
		ID:         env.ID,
		Kind:       kind,
		Mime:       mime,
		Filename:   filename,
		ByteSize:   len(data),
		Width:      width,
		Height:     height,
		BatchID:    batch.ID,
		BatchIndex: batch.Index,
		BatchTotal: batch.Total,
		SavedPath:  savedPath,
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
		BatchID:        batch.ID,
		BatchIndex:     batch.Index,
		BatchTotal:     batch.Total,
	})
	return res, nil
}
