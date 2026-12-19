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

// InboxDir returns the directory where incoming file payloads are saved.
func (d *Daemon) InboxDir() string {
	d.mu.Lock()
	custom := d.inboxDir
	d.mu.Unlock()
	if custom != "" {
		return custom
	}
	return filepath.Join(os.TempDir(), "airclipboard-inbox")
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
	return filepath.Join(os.TempDir(), "airclipboard-media")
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
	base = strings.TrimLeft(base, ".")
	base = strings.TrimSpace(base)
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
	cleaned := strings.TrimSpace(b.String())
	if cleaned == "" || cleaned == "." || cleaned == ".." {
		return "file.bin"
	}
	if len(cleaned) > 128 {
		ext := filepath.Ext(cleaned)
		if len(ext) > 16 {
			ext = ""
		}
		cleaned = cleaned[:128-len(ext)] + ext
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

// PushClipboard reads the current system clipboard (text first, then image)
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
	if mime == "" {
		mime = "image/png"
	}
	return d.PushMedia(ctx, crypto.KindImage, mime, filename, data, width, height)
}

func (d *Daemon) PushFile(ctx context.Context, path string) (transport.PushResult, error) {
	info, err := os.Stat(path)
	if err != nil {
		return transport.PushResult{}, err
	}
	if info.IsDir() {
		return transport.PushResult{}, errors.New("cannot push a directory")
	}
	if info.Size() > crypto.MaxMediaBytes {
		return transport.PushResult{}, fmt.Errorf("file exceeds %d bytes limit", crypto.MaxMediaBytes)
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return transport.PushResult{}, err
	}
	if len(data) == 0 {
		return transport.PushResult{}, errors.New("file is empty")
	}
	mime := http.DetectContentType(data)
	kind := crypto.KindFile
	var width, height int
	if strings.HasPrefix(mime, "image/") {
		kind = crypto.KindImage
		if cfg, _, cfgErr := image.DecodeConfig(bytes.NewReader(data)); cfgErr == nil {
			width = cfg.Width
			height = cfg.Height
		}
	}
	return d.PushMedia(ctx, kind, mime, filepath.Base(path), data, width, height)
}

func (d *Daemon) PushMedia(ctx context.Context, kind, mime, filename string, data []byte, width, height int) (transport.PushResult, error) {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return transport.PushResult{}, ErrNotPaired
	}
	env, err := crypto.EncryptMediaEnvelope(encKey, chID, cfg.SenderID, cfg.DeviceName, kind, mime, filename, data, width, height)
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
	nowUnix := time.Now().UTC().Unix()
	d.mu.Lock()
	d.lastSyncUnix = nowUnix
	d.lastSyncSender = cfg.DeviceName
	d.lastRoute = res.Route
	envForHist := env
	d.recordRecentLocked(RecentPayload{
		ID:        env.ID,
		Kind:      kind,
		Mime:      mime,
		Filename:  filename,
		ByteSize:  len(data),
		Width:     width,
		Height:    height,
		SavedPath: savedPath,
		Sender:    cfg.DeviceName,
		Direction: "sent",
		Route:     res.Route,
		TS:        nowUnix,
	}, &envForHist)
	d.mu.Unlock()
	d.wsHub.BroadcastEnvelope(env)
	d.emit(Event{Type: "clipboard_sent", Sender: cfg.DeviceName, Route: res.Route})
	return res, nil
}
