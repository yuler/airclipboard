package daemon

import (
	"bytes"
	"context"
	"errors"
	"image"
	"os"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

const (
	maxRecentPayloads       = 50
	maxHistoryEnvelopeBytes = 64 * 1024 * 1024 // 64 MiB cap on cached wire envelopes
	catchupAutoWriteWindow  = 5 * time.Minute
)

var ErrRecentNotFound = errors.New("recent payload not found")

// RecentPayload is a decrypted shared group clipboard item kept in memory (max 50).
type RecentPayload struct {
	ID         string   `json:"id"`
	Kind       string   `json:"kind,omitempty"`
	Text       string   `json:"text,omitempty"`
	Mime       string   `json:"mime,omitempty"`
	Filename   string   `json:"filename,omitempty"`
	ByteSize   int      `json:"byte_size,omitempty"`
	Width      int      `json:"width,omitempty"`
	Height     int      `json:"height,omitempty"`
	Duration   float64  `json:"duration,omitempty"`
	Thumbnail  string   `json:"thumbnail,omitempty"`
	BlobID     string   `json:"blob_id,omitempty"`
	LANOnly    bool     `json:"lan_only,omitempty"`
	DirectURLs []string `json:"direct_urls,omitempty"`
	BatchID    string   `json:"batch_id,omitempty"`
	BatchIndex int      `json:"batch_index,omitempty"`
	BatchTotal int      `json:"batch_total,omitempty"`
	SavedPath  string   `json:"saved_path,omitempty"`
	Sender     string   `json:"sender"`
	Direction  string   `json:"direction"` // "sent" | "received"
	Route      string   `json:"route"`
	Queued     bool     `json:"queued,omitempty"`
	TS         int64    `json:"ts"`
}

func (d *Daemon) recordRecentLocked(item RecentPayload, env *crypto.WireEnvelope) {
	if item.TS == 0 {
		item.TS = time.Now().UTC().Unix()
	}
	if d.deletedIDs != nil {
		if _, dead := d.deletedIDs[item.ID]; dead {
			return
		}
	}
	if d.clearBeforeTS > 0 && item.TS <= d.clearBeforeTS {
		return
	}

	var replacedIDs []string
	next := make([]RecentPayload, 0, maxRecentPayloads)
	next = append(next, item)
	for _, existing := range d.recent {
		// History sync re-records items without delivery state; keep the
		// queued flag that was computed when this device sent the item.
		if existing.ID == item.ID && existing.Queued && !item.Queued {
			item.Queued = true
			next[0].Queued = true
		}
		sameText := item.Text != "" && existing.Text == item.Text &&
			(item.Kind == "" || item.Kind == crypto.KindText) &&
			(existing.Kind == "" || existing.Kind == crypto.KindText)
		if existing.ID == item.ID || sameText {
			if existing.ID != item.ID {
				replacedIDs = append(replacedIDs, existing.ID)
			}
			if existing.SavedPath != "" && existing.SavedPath != item.SavedPath {
				d.removeCachedPayloadFileLocked(existing.SavedPath)
			}
			continue
		}
		if len(next) >= maxRecentPayloads {
			d.removeCachedPayloadFileLocked(existing.SavedPath)
			if existing.BlobID != "" && d.blobs != nil {
				delete(d.blobs, existing.BlobID)
			}
			continue
		}
		next = append(next, existing)
	}
	d.recent = next

	if env != nil {
		d.recordEnvelopeLocked(*env, replacedIDs)
	}
}

func (d *Daemon) recordEnvelopeLocked(env crypto.WireEnvelope, dropIDs []string) {
	drop := make(map[string]struct{}, len(dropIDs)+1)
	drop[env.ID] = struct{}{}
	for _, id := range dropIDs {
		drop[id] = struct{}{}
	}
	next := make([]crypto.WireEnvelope, 0, maxRecentPayloads)
	next = append(next, env)
	totalBytes := len(env.Ciphertext)
	for _, existing := range d.historyEnvelopes {
		if _, skip := drop[existing.ID]; skip {
			continue
		}
		if len(next) >= maxRecentPayloads {
			break
		}
		if len(next) >= 1 && totalBytes+len(existing.Ciphertext) > maxHistoryEnvelopeBytes {
			break
		}
		totalBytes += len(existing.Ciphertext)
		next = append(next, existing)
	}
	d.historyEnvelopes = next
}

func (d *Daemon) applyDeleteLocked(targetID string) bool {
	if targetID == "" {
		return false
	}
	if d.deletedIDs == nil {
		d.deletedIDs = make(map[string]struct{})
	}
	d.deletedIDs[targetID] = struct{}{}

	changed := false
	nextRecent := d.recent[:0]
	for _, item := range d.recent {
		if item.ID == targetID {
			changed = true
			d.removeCachedPayloadFileLocked(item.SavedPath)
			if item.BlobID != "" && d.blobs != nil {
				delete(d.blobs, item.BlobID)
			}
			continue
		}
		nextRecent = append(nextRecent, item)
	}
	d.recent = nextRecent

	nextEnv := d.historyEnvelopes[:0]
	for _, env := range d.historyEnvelopes {
		if env.ID == targetID {
			changed = true
			continue
		}
		nextEnv = append(nextEnv, env)
	}
	d.historyEnvelopes = nextEnv
	if d.latestEnvelope != nil && d.latestEnvelope.ID == targetID {
		if len(d.historyEnvelopes) > 0 {
			c := d.historyEnvelopes[0]
			d.latestEnvelope = &c
		} else {
			d.latestEnvelope = nil
		}
	}
	return changed
}

func (d *Daemon) applyClearLocked(beforeTS int64) bool {
	if beforeTS > d.clearBeforeTS {
		d.clearBeforeTS = beforeTS
	}
	changed := false
	nextRecent := d.recent[:0]
	keptIDs := make(map[string]struct{}, len(d.recent))
	for _, item := range d.recent {
		if item.TS <= beforeTS {
			changed = true
			d.removeCachedPayloadFileLocked(item.SavedPath)
			if item.BlobID != "" && d.blobs != nil {
				delete(d.blobs, item.BlobID)
			}
			continue
		}
		nextRecent = append(nextRecent, item)
		keptIDs[item.ID] = struct{}{}
	}
	d.recent = nextRecent

	nextEnv := d.historyEnvelopes[:0]
	for _, env := range d.historyEnvelopes {
		if _, ok := keptIDs[env.ID]; ok {
			nextEnv = append(nextEnv, env)
		} else {
			changed = true
		}
	}
	d.historyEnvelopes = nextEnv
	if len(d.historyEnvelopes) > 0 {
		c := d.historyEnvelopes[0]
		d.latestEnvelope = &c
	} else {
		d.latestEnvelope = nil
	}
	return changed
}

func (d *Daemon) Recent() []RecentPayload {
	d.mu.Lock()
	defer d.mu.Unlock()
	out := make([]RecentPayload, len(d.recent))
	copy(out, d.recent)
	return out
}

func (d *Daemon) loadRecentMediaBytes(item RecentPayload) ([]byte, error) {
	if item.LANOnly {
		return nil, errors.New("LAN blob exceeds inline media memory limit")
	}
	if item.SavedPath != "" {
		if info, statErr := os.Stat(item.SavedPath); statErr == nil && !info.IsDir() && info.Size() > 0 && info.Size() <= crypto.MaxMediaBytes {
			if raw, err := os.ReadFile(item.SavedPath); err == nil && len(raw) > 0 {
				return raw, nil
			}
		}
	}
	d.mu.Lock()
	var match *crypto.WireEnvelope
	for i := range d.historyEnvelopes {
		if d.historyEnvelopes[i].ID == item.ID {
			c := d.historyEnvelopes[i]
			match = &c
			break
		}
	}
	chID := d.channelID
	encKey := d.encKey
	d.mu.Unlock()
	if match == nil || len(encKey) == 0 {
		return nil, ErrRecentNotFound
	}
	payload, err := crypto.DecryptEnvelope(encKey, chID, *match)
	if err != nil {
		return nil, err
	}
	raw, err := payload.DecodeMediaData()
	if err != nil {
		return nil, err
	}
	if item.Kind == crypto.KindImage && len(raw) > 0 {
		mime := item.Mime
		if mime == "" {
			mime = payload.Mime
		}
		if mime == "" {
			mime = "image/png"
		}
		if cached, cacheErr := saveMediaCacheFile(d.MediaCacheDir(), item.ID, mime, raw); cacheErr == nil && cached != "" {
			d.mu.Lock()
			for i := range d.recent {
				if d.recent[i].ID == item.ID {
					d.recent[i].SavedPath = cached
					break
				}
			}
			d.mu.Unlock()
		}
	}
	return raw, nil
}

// RecentMedia returns the raw bytes, MIME type, and filename for a media history item.
func (d *Daemon) RecentMedia(id string) ([]byte, string, string, error) {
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
	d.mu.Unlock()
	if !found {
		return nil, "", "", ErrRecentNotFound
	}
	if target.Kind != crypto.KindImage && target.Kind != crypto.KindFile {
		return nil, "", "", ErrRecentNotFound
	}
	raw, err := d.loadRecentMediaBytes(target)
	if err != nil {
		return nil, "", "", err
	}
	mime := target.Mime
	if mime == "" {
		if target.Kind == crypto.KindImage {
			mime = "image/png"
		} else {
			mime = "application/octet-stream"
		}
	}
	return raw, mime, target.Filename, nil
}

func (d *Daemon) WriteRecent(id string) error {
	return d.WriteRecentContext(context.Background(), id)
}

func (d *Daemon) WriteRecentContext(ctx context.Context, id string) error {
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
	if !found {
		d.mu.Unlock()
		return ErrRecentNotFound
	}
	if target.Kind == crypto.KindImage {
		d.mu.Unlock()
		imgClip, ok := d.clip.(clipboard.ImageProvider)
		if !ok {
			return errors.New("image clipboard is not supported on this platform")
		}
		raw, err := d.loadRecentMediaBytes(target)
		if err != nil {
			return err
		}
		mime := target.Mime
		if mime == "" {
			mime = "image/png"
		}
		d.mu.Lock()
		d.recordLastImageHashLocked(raw, mime)
		d.mu.Unlock()
		return imgClip.WriteImage(raw, mime)
	}
	if target.Kind == crypto.KindFile {
		savedPath := target.SavedPath
		needsDownload := target.LANOnly && target.BlobID != ""
		if needsDownload && savedPath != "" {
			if info, err := os.Stat(savedPath); err != nil || info.IsDir() || info.Size() == 0 {
				savedPath = ""
			}
		}
		d.mu.Unlock()

		if needsDownload && savedPath == "" {
			downloaded, _, err := d.DownloadRecentBlob(ctx, id)
			if err != nil {
				return err
			}
			savedPath = downloaded
		}
		if savedPath != "" {
			if info, err := os.Stat(savedPath); err == nil && !info.IsDir() {
				if fp, ok := d.clip.(clipboard.FileURLsProvider); ok {
					return fp.WriteFileURLs([]string{savedPath})
				}
			}
		}
		text := savedPath
		if text == "" {
			text = target.Filename
		}
		d.mu.Lock()
		d.lastClipHash = clipboard.HashText(text)
		d.mu.Unlock()
		return d.clip.Write(text)
	}
	// Set lastClipHash before writing so watchClipboard does not re-push this payload.
	d.lastClipHash = clipboard.HashText(target.Text)
	d.mu.Unlock()

	return d.clip.Write(target.Text)
}

func (d *Daemon) RebroadcastRecent(ctx context.Context, id string) (transport.PushResult, error) {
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
	d.mu.Unlock()
	if !found {
		return transport.PushResult{}, ErrRecentNotFound
	}
	switch target.Kind {
	case crypto.KindImage:
		raw, err := d.loadRecentMediaBytes(target)
		if err != nil {
			return transport.PushResult{}, err
		}
		return d.PushImage(ctx, raw, target.Mime, target.Filename, target.Width, target.Height)
	case crypto.KindFile:
		if target.LANOnly && target.BlobID != "" {
			if target.SavedPath == "" {
				return transport.PushResult{}, errors.New("LAN blob file is not downloaded locally")
			}
			return d.PushFileWithMeta(ctx, target.SavedPath, FilePushMeta{
				Mime:            target.Mime,
				Filename:        target.Filename,
				Width:           target.Width,
				Height:          target.Height,
				Duration:        target.Duration,
				ThumbnailBase64: target.Thumbnail,
			})
		}
		raw, err := d.loadRecentMediaBytes(target)
		if err != nil {
			return transport.PushResult{}, err
		}
		return d.PushMedia(ctx, crypto.KindFile, target.Mime, target.Filename, raw, 0, 0)
	default:
		return d.PushText(ctx, target.Text)
	}
}

// DeleteRecent removes a history item locally, purges it from Relay, and broadcasts
// an encrypted tombstone so every device in the group removes it as well.
func (d *Daemon) DeleteRecent(ctx context.Context, id string) error {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return ErrNotPaired
	}
	d.mu.Lock()
	d.applyDeleteLocked(id)
	d.mu.Unlock()

	_ = client.DeleteHistoryItem(ctx, chID, id)

	env, err := crypto.EncryptControlEnvelope(encKey, chID, cfg.SenderID, cfg.DeviceName, crypto.OpDelete, id)
	if err == nil {
		d.markSeen(env.ID)
		_, _ = client.Push(ctx, chID, env)
		d.wsHub.BroadcastEnvelope(env)
	}
	d.emit(Event{Type: "history_changed", Sender: cfg.DeviceName})
	return nil
}

// ClearRecent wipes shared group history locally, purges Relay's queue, and broadcasts
// an encrypted clear watermark so all online and offline group members clear too.
func (d *Daemon) ClearRecent(ctx context.Context) error {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return ErrNotPaired
	}
	nowUnix := time.Now().UTC().Unix()
	d.mu.Lock()
	d.applyClearLocked(nowUnix)
	d.mu.Unlock()

	_ = client.ClearHistory(ctx, chID)

	env, err := crypto.EncryptPayload(encKey, chID, cfg.SenderID, crypto.PlaintextPayload{
		Op:     crypto.OpClear,
		Sender: cfg.DeviceName,
		TS:     nowUnix,
	})
	if err == nil {
		d.markSeen(env.ID)
		_, _ = client.Push(ctx, chID, env)
		d.wsHub.BroadcastEnvelope(env)
	}
	d.emit(Event{Type: "history_changed", Sender: cfg.DeviceName})
	return nil
}

// SyncHistory fetches the encrypted history queue from Direct/Relay and merges it
// into the active group's shared history. When an unseen incoming payload arrived
// within catchupAutoWriteWindow (5 minutes) and auto_write_clipboard is enabled,
// it is also written to the system clipboard and announced via clipboard_received.
func (d *Daemon) SyncHistory(ctx context.Context) (int, error) {
	cfg, chID, encKey, client := d.currentConfig()
	if cfg == nil {
		return 0, ErrNotPaired
	}
	items, route, err := client.FetchHistory(ctx, chID)
	if err != nil {
		return 0, err
	}
	if len(items) == 0 {
		return 0, nil
	}

	type decodedItem struct {
		env     crypto.WireEnvelope
		payload crypto.PlaintextPayload
	}
	decoded := make([]decodedItem, 0, len(items))
	var maxClearTS int64
	deleted := make(map[string]struct{})
	for _, env := range items {
		if !crypto.ValidMessageID(env.ID) {
			continue
		}
		p, err := crypto.DecryptEnvelope(encKey, chID, env)
		if err != nil {
			continue
		}
		if p.BatchID != "" && !crypto.ValidBlobID(p.BatchID) {
			continue
		}
		if p.IsLANBlob() && !crypto.ValidBlobID(p.BlobID) {
			continue
		}
		p.Thumbnail = sanitizeThumbnailBase64(p.Thumbnail)
		switch p.Op {
		case crypto.OpClear:
			if p.TS > maxClearTS {
				maxClearTS = p.TS
			}
		case crypto.OpDelete:
			if p.TargetID != "" {
				deleted[p.TargetID] = struct{}{}
			}
		default:
			kind := p.EffectiveKind()
			if kind == crypto.KindImage || kind == crypto.KindFile {
				if p.IsLANBlob() {
					decoded = append(decoded, decodedItem{env: env, payload: p})
				} else if raw, err := p.DecodeMediaData(); err == nil && len(raw) > 0 {
					decoded = append(decoded, decodedItem{env: env, payload: p})
				}
			} else if p.Text != "" && len(p.Text) <= crypto.MaxTextBytes {
				decoded = append(decoded, decodedItem{env: env, payload: p})
			}
		}
	}

	now := time.Now()
	nowUnix := now.UTC().Unix()
	var (
		newestUnseen      *decodedItem
		newestUnseenImage []byte
		unseenCount       int
	)

	d.mu.Lock()
	if maxClearTS > 0 {
		d.applyClearLocked(maxClearTS)
	}
	for id := range deleted {
		d.applyDeleteLocked(id)
	}
	existingIDs := make(map[string]struct{}, len(d.recent))
	for _, r := range d.recent {
		existingIDs[r.ID] = struct{}{}
	}
	// items arrive newest-first; apply oldest-first so newest ends up at index 0.
	merged := 0
	for i := len(decoded) - 1; i >= 0; i-- {
		it := decoded[i]
		isDeleted := false
		if d.deletedIDs != nil {
			_, isDeleted = d.deletedIDs[it.env.ID]
		}
		isCleared := d.clearBeforeTS > 0 && it.payload.TS > 0 && it.payload.TS <= d.clearBeforeTS
		_, alreadySeen := d.seenIDs[it.env.ID]
		_, alreadyRecent := existingIDs[it.env.ID]
		isUnseenIncoming := it.env.SenderID != cfg.SenderID && !isDeleted && !isCleared && !alreadySeen && !alreadyRecent
		d.seenIDs[it.env.ID] = now

		dir := "received"
		if it.env.SenderID == cfg.SenderID {
			dir = "sent"
		}
		itemTS := it.payload.TS
		if itemTS == 0 {
			itemTS = nowUnix
		}
		envCopy := it.env
		rp := RecentPayload{
			ID:         it.env.ID,
			Kind:       it.payload.Kind,
			Text:       it.payload.Text,
			Mime:       it.payload.Mime,
			Filename:   it.payload.Filename,
			ByteSize:   it.payload.ByteSize,
			Width:      it.payload.Width,
			Height:     it.payload.Height,
			Duration:   it.payload.Duration,
			Thumbnail:  it.payload.Thumbnail,
			BlobID:     it.payload.BlobID,
			LANOnly:    it.payload.LANOnly,
			DirectURLs: it.payload.DirectURLs,
			BatchID:    it.payload.BatchID,
			BatchIndex: it.payload.BatchIndex,
			BatchTotal: it.payload.BatchTotal,
			Sender:     it.payload.Sender,
			Direction:  dir,
			Route:      route,
			TS:         itemTS,
		}
		var rawMedia []byte
		if it.payload.IsLANBlob() {
			if d.blobs != nil {
				rp.SavedPath = d.blobs[it.payload.BlobID]
			}
		} else if it.payload.Data != "" {
			if raw, err := it.payload.DecodeMediaData(); err == nil {
				rawMedia = raw
				rp.ByteSize = len(raw)
				if it.payload.EffectiveKind() == crypto.KindImage {
					if rp.Width == 0 || rp.Height == 0 {
						if imgCfg, _, cfgErr := image.DecodeConfig(bytes.NewReader(raw)); cfgErr == nil {
							rp.Width = imgCfg.Width
							rp.Height = imgCfg.Height
						}
					}
					if cached, cacheErr := saveMediaCacheFile(d.mediaCacheDirLocked(), it.env.ID, it.payload.Mime, raw); cacheErr == nil {
						rp.SavedPath = cached
					}
				}
			}
		}
		d.recordRecentLocked(rp, &envCopy)
		merged++

		if isUnseenIncoming {
			unseenCount++
			itCopy := it
			itCopy.payload.TS = itemTS
			newestUnseen = &itCopy
			newestUnseenImage = rawMedia
			d.lastSyncUnix = nowUnix
			d.lastSyncSender = it.payload.Sender
			d.lastRoute = route
			d.recordPeerLocked(it.env.SenderID, it.payload.Sender, route, nowUnix)
		}
	}

	autoWrote := false
	var writeText string
	var writeImageBytes []byte
	var writeImageMime string
	if newestUnseen != nil {
		age := now.Sub(time.Unix(newestUnseen.payload.TS, 0))
		fresh := age <= catchupAutoWriteWindow
		if fresh && cfg.ShouldAutoWriteClipboard() && newestUnseen.payload.BatchID == "" {
			kind := newestUnseen.payload.EffectiveKind()
			switch kind {
			case crypto.KindText:
				if newestUnseen.payload.Text != "" {
					d.lastClipHash = clipboard.HashText(newestUnseen.payload.Text)
					writeText = newestUnseen.payload.Text
					autoWrote = true
				}
			case crypto.KindImage:
				if !newestUnseen.payload.IsLANBlob() && len(newestUnseenImage) > 0 {
					mime := newestUnseen.payload.Mime
					if mime == "" {
						mime = "image/png"
					}
					d.recordLastImageHashLocked(newestUnseenImage, mime)
					writeImageBytes = newestUnseenImage
					writeImageMime = mime
					autoWrote = true
				}
			}
		}
	}
	d.mu.Unlock()

	if writeText != "" {
		_ = d.clip.Write(writeText)
	} else if len(writeImageBytes) > 0 {
		if imgClip, ok := d.clip.(clipboard.ImageProvider); ok {
			_ = imgClip.WriteImage(writeImageBytes, writeImageMime)
		}
	}

	if autoWrote && newestUnseen != nil {
		d.emit(Event{
			Type:       "clipboard_received",
			Sender:     newestUnseen.payload.Sender,
			Route:      route,
			BatchID:    newestUnseen.payload.BatchID,
			BatchIndex: newestUnseen.payload.BatchIndex,
			BatchTotal: newestUnseen.payload.BatchTotal,
		})
	}
	d.emit(Event{Type: "history_changed", Route: route, Size: unseenCount})
	return merged, nil
}
