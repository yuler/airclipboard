package daemon

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

// BatchSkippedItem describes a file excluded during pre-flight validation.
type BatchSkippedItem struct {
	Path   string `json:"path"`
	Reason string `json:"reason"`
}

// BatchSentItem describes one successfully pushed item in a batch.
type BatchSentItem struct {
	Path       string `json:"path"`
	Filename   string `json:"filename"`
	Route      string `json:"route"`
	LANOnly    bool   `json:"lan_only,omitempty"`
	BatchIndex int    `json:"batch_index"`
}

// BatchPushResult is returned by PushBatch / POST /push-batch.
type BatchPushResult struct {
	BatchID        string             `json:"batch_id"`
	Total          int                `json:"total"`
	Sent           []BatchSentItem    `json:"sent"`
	Skipped        []BatchSkippedItem `json:"skipped,omitempty"`
	DeliveredCount int                `json:"delivered_count"`
	Queued         bool               `json:"queued,omitempty"`
}

// BatchSaveResult is returned by SaveBatch / POST /recent/batch/{batch_id}/save.
type BatchSaveResult struct {
	BatchID    string             `json:"batch_id"`
	SavedDir   string             `json:"saved_dir"`
	SavedPaths []string           `json:"saved_paths"`
	Failed     []BatchSkippedItem `json:"failed,omitempty"`
}

// PreflightBatchPaths filters directories, empty/missing files, >1 GiB files,
// >4 MiB files when LAN direct is unavailable, and caps the batch at crypto.MaxBatchItems.
func PreflightBatchPaths(paths []string, allowLANBlob bool) (valid []string, skipped []BatchSkippedItem) {
	for _, raw := range paths {
		p := strings.TrimSpace(raw)
		if p == "" {
			continue
		}
		if len(valid) >= crypto.MaxBatchItems {
			skipped = append(skipped, BatchSkippedItem{
				Path:   p,
				Reason: fmt.Sprintf("exceeds max batch limit (%d items)", crypto.MaxBatchItems),
			})
			continue
		}
		info, err := os.Stat(p)
		if err != nil {
			skipped = append(skipped, BatchSkippedItem{Path: p, Reason: err.Error()})
			continue
		}
		if info.IsDir() {
			skipped = append(skipped, BatchSkippedItem{Path: p, Reason: "directory not supported"})
			continue
		}
		if info.Size() <= 0 {
			skipped = append(skipped, BatchSkippedItem{Path: p, Reason: "empty file"})
			continue
		}
		if info.Size() > crypto.MaxLANBlobBytes {
			skipped = append(skipped, BatchSkippedItem{Path: p, Reason: "exceeds 1 GiB limit"})
			continue
		}
		if info.Size() > crypto.MaxMediaBytes && !allowLANBlob {
			skipped = append(skipped, BatchSkippedItem{Path: p, Reason: "exceeds 4 MiB limit (LAN direct unavailable)"})
			continue
		}
		valid = append(valid, p)
	}
	return valid, skipped
}

func (d *Daemon) hasLANDirectSupport() bool {
	return d.DirectAddr() != ""
}

// PushBatch pre-flights paths, assigns a shared batch_id and final batch_total,
// and pushes each valid file sequentially.
func (d *Daemon) PushBatch(ctx context.Context, paths []string) (BatchPushResult, error) {
	cfg, _, _, _ := d.currentConfig()
	if cfg == nil {
		return BatchPushResult{}, ErrNotPaired
	}
	valid, skipped := PreflightBatchPaths(paths, d.hasLANDirectSupport())
	if len(valid) == 0 {
		return BatchPushResult{Skipped: skipped}, fmt.Errorf("%w: no valid files to push", ErrInvalidConfig)
	}

	var batchID string
	if len(valid) > 1 {
		idBytes, err := crypto.RandomBytes(12)
		if err != nil {
			return BatchPushResult{}, err
		}
		batchID = crypto.EncodeB64URL(idBytes)
	}

	res := BatchPushResult{
		BatchID: batchID,
		Total:   len(valid),
		Sent:    make([]BatchSentItem, 0, len(valid)),
		Skipped: skipped,
	}

	for i, p := range valid {
		if err := ctx.Err(); err != nil {
			return res, err
		}
		info, _ := os.Stat(p)
		var batch crypto.BatchMeta
		if batchID != "" {
			batch = crypto.BatchMeta{ID: batchID, Index: i, Total: len(valid)}
		}
		pushRes, err := d.PushFileWithMeta(ctx, p, FilePushMeta{
			Filename: filepath.Base(p),
			Batch:    batch,
		})
		if err != nil {
			res.Skipped = append(res.Skipped, BatchSkippedItem{Path: p, Reason: err.Error()})
			continue
		}
		res.Sent = append(res.Sent, BatchSentItem{
			Path:       p,
			Filename:   filepath.Base(p),
			Route:      pushRes.Route,
			LANOnly:    info != nil && info.Size() > crypto.MaxMediaBytes,
			BatchIndex: i,
		})
		if pushRes.DeliveredCount > res.DeliveredCount {
			res.DeliveredCount = pushRes.DeliveredCount
		} else if len(res.Sent) == 1 {
			res.DeliveredCount = pushRes.DeliveredCount
		}
	}
	if len(res.Sent) == 0 {
		return res, errors.New("all batch items failed to push")
	}
	res.Queued = res.DeliveredCount == 0
	return res, nil
}

func (d *Daemon) batchItemsLocked(batchID string) []RecentPayload {
	var items []RecentPayload
	for _, it := range d.recent {
		if it.BatchID == batchID {
			items = append(items, it)
		}
	}
	sort.Slice(items, func(i, j int) bool {
		if items[i].BatchIndex != items[j].BatchIndex {
			return items[i].BatchIndex < items[j].BatchIndex
		}
		return items[i].TS < items[j].TS
	})
	return items
}

func defaultBatchSaveDir(itemCount int) (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	downloads := filepath.Join(home, "Downloads")
	if itemCount >= 2 {
		stamp := time.Now().Format("20060102-1504")
		return filepath.Join(downloads, "AirClipboard-"+stamp), nil
	}
	return downloads, nil
}

func uniqueDestPath(dir, filename string) (string, error) {
	cleanDir := filepath.Clean(dir)
	safe := sanitizeFilename(filename)
	check := func(p string) (string, bool, error) {
		clean := filepath.Clean(p)
		if !strings.HasPrefix(clean, cleanDir+string(filepath.Separator)) {
			return "", false, errors.New("resolved destination escapes target directory")
		}
		_, err := os.Lstat(clean)
		if errors.Is(err, os.ErrNotExist) {
			return clean, true, nil
		}
		if err != nil {
			return "", false, err
		}
		return clean, false, nil
	}
	if c, ok, err := check(filepath.Join(cleanDir, safe)); err != nil {
		return "", err
	} else if ok {
		return c, nil
	}
	ext := filepath.Ext(safe)
	stem := strings.TrimSuffix(safe, ext)
	for i := 1; i < 1000; i++ {
		if c, ok, err := check(filepath.Join(cleanDir, fmt.Sprintf("%s (%d)%s", stem, i, ext))); err != nil {
			return "", err
		} else if ok {
			return c, nil
		}
	}
	c := filepath.Clean(filepath.Join(cleanDir, fmt.Sprintf("%s-%d%s", stem, time.Now().UnixNano(), ext)))
	if !strings.HasPrefix(c, cleanDir+string(filepath.Separator)) {
		return "", errors.New("resolved destination escapes target directory")
	}
	return c, nil
}

func copyFileAtomic(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	// O_CREATE|O_EXCL refuses to follow an existing or dangling symlink at dst.
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		_ = out.Close()
		_ = os.Remove(dst)
		return err
	}
	return out.Close()
}

func writeFileExclusive(dst string, data []byte) error {
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	if _, err := out.Write(data); err != nil {
		_ = out.Close()
		_ = os.Remove(dst)
		return err
	}
	return out.Close()
}

// SaveBatch saves every item in batchID into targetDir (auto-creating
// ~/Downloads/AirClipboard-YYYYMMDD-HHMM/ when targetDir is empty and >=2 items).
// Undownloaded LAN-only blobs are fetched on demand.
func (d *Daemon) SaveBatch(ctx context.Context, batchID, targetDir string) (BatchSaveResult, error) {
	if !crypto.ValidBlobID(batchID) {
		return BatchSaveResult{}, fmt.Errorf("%w: invalid batch_id", ErrInvalidConfig)
	}
	d.mu.Lock()
	items := d.batchItemsLocked(batchID)
	d.mu.Unlock()
	if len(items) == 0 {
		return BatchSaveResult{}, ErrRecentNotFound
	}

	destDir := strings.TrimSpace(targetDir)
	if destDir == "" {
		var err error
		destDir, err = defaultBatchSaveDir(len(items))
		if err != nil {
			return BatchSaveResult{}, err
		}
	}
	if err := os.MkdirAll(destDir, 0o700); err != nil {
		return BatchSaveResult{}, err
	}

	res := BatchSaveResult{
		BatchID:  batchID,
		SavedDir: destDir,
	}

	for _, item := range items {
		name := item.Filename
		if name == "" {
			name = item.ID + extForMime(item.Mime)
		}
		dest, err := uniqueDestPath(destDir, name)
		if err != nil {
			res.Failed = append(res.Failed, BatchSkippedItem{Path: name, Reason: err.Error()})
			continue
		}

		if item.LANOnly && item.BlobID != "" && item.SavedPath == "" {
			savedPath, _, err := d.DownloadRecentBlob(ctx, item.ID)
			if err != nil {
				res.Failed = append(res.Failed, BatchSkippedItem{Path: name, Reason: err.Error()})
				continue
			}
			item.SavedPath = savedPath
		}

		if item.SavedPath != "" {
			if err := copyFileAtomic(item.SavedPath, dest); err != nil {
				res.Failed = append(res.Failed, BatchSkippedItem{Path: name, Reason: err.Error()})
				continue
			}
			res.SavedPaths = append(res.SavedPaths, dest)
			continue
		}

		raw, _, _, err := d.RecentMedia(item.ID)
		if err != nil {
			res.Failed = append(res.Failed, BatchSkippedItem{Path: name, Reason: err.Error()})
			continue
		}
		if err := writeFileExclusive(dest, raw); err != nil {
			res.Failed = append(res.Failed, BatchSkippedItem{Path: name, Reason: err.Error()})
			continue
		}
		res.SavedPaths = append(res.SavedPaths, dest)
	}
	return res, nil
}

// WriteBatchToClipboard writes local/downloaded file paths for batchID to the
// system clipboard (fileURL / text/uri-list) without triggering an echo push.
func (d *Daemon) WriteBatchToClipboard(batchID string) ([]string, error) {
	return d.WriteBatchToClipboardContext(context.Background(), batchID)
}

// WriteBatchToClipboardContext auto-downloads any undownloaded LAN blobs in
// batchID and writes the local file paths to the system clipboard.
func (d *Daemon) WriteBatchToClipboardContext(ctx context.Context, batchID string) ([]string, error) {
	if !crypto.ValidBlobID(batchID) {
		return nil, fmt.Errorf("%w: invalid batch_id", ErrInvalidConfig)
	}
	d.mu.Lock()
	items := d.batchItemsLocked(batchID)
	d.mu.Unlock()
	if len(items) == 0 {
		return nil, ErrRecentNotFound
	}
	var paths []string
	for _, it := range items {
		p := it.SavedPath
		if p != "" {
			if info, err := os.Stat(p); err != nil || info.IsDir() {
				p = ""
			}
		}
		if p == "" && it.LANOnly && it.BlobID != "" {
			if downloaded, _, err := d.DownloadRecentBlob(ctx, it.ID); err == nil && downloaded != "" {
				p = downloaded
			}
		}
		if p != "" {
			paths = append(paths, p)
		}
	}
	if len(paths) == 0 {
		return nil, errors.New("no local files available in batch (download LAN blobs first)")
	}
	fp, ok := d.clip.(clipboard.FileURLsProvider)
	if !ok {
		return paths, errors.New("clipboard does not support multi-file URLs on this platform")
	}
	if err := fp.WriteFileURLs(paths); err != nil {
		return nil, err
	}
	return paths, nil
}
