package daemon

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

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

func (d *Daemon) applyIncomingMedia(payload crypto.PlaintextPayload, envID string, autoWrite bool) (savedPath string, byteSize int, err error) {
	raw, err := payload.DecodeMediaData()
	if err != nil {
		return "", 0, err
	}
	byteSize = len(raw)

	switch payload.EffectiveKind() {
	case crypto.KindImage:
		if autoWrite {
			if imgClip, ok := d.clip.(clipboard.ImageProvider); ok {
				mime := payload.Mime
				if mime == "" {
					mime = "image/png"
				}
				if err := imgClip.WriteImage(raw, mime); err != nil {
					return "", byteSize, err
				}
			}
		}
		return "", byteSize, nil
	case crypto.KindFile:
		name := payload.Filename
		if name == "" {
			name = "file.bin"
		}
		saved, err := saveInboxFile(d.InboxDir(), envID, name, raw)
		if err != nil {
			return "", byteSize, err
		}
		return saved, byteSize, nil
	default:
		return "", byteSize, fmt.Errorf("unsupported media kind: %s", payload.Kind)
	}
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
	if strings.HasPrefix(mime, "image/") {
		kind = crypto.KindImage
	}
	return d.PushMedia(ctx, kind, mime, filepath.Base(path), data, 0, 0)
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
