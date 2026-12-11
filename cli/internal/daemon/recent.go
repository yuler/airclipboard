package daemon

import (
	"errors"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
)

const maxRecentPayloads = 5

var ErrRecentNotFound = errors.New("recent payload not found")

// RecentPayload is a decrypted clipboard payload kept in memory only (max 5).
type RecentPayload struct {
	ID        string `json:"id"`
	Text      string `json:"text"`
	Sender    string `json:"sender"`
	Direction string `json:"direction"` // "sent" | "received"
	Route     string `json:"route"`
	TS        int64  `json:"ts"`
}

func (d *Daemon) recordRecentLocked(item RecentPayload) {
	if item.TS == 0 {
		item.TS = time.Now().UTC().Unix()
	}
	next := make([]RecentPayload, 0, maxRecentPayloads)
	next = append(next, item)
	for _, existing := range d.recent {
		if existing.ID == item.ID {
			continue
		}
		if len(next) >= maxRecentPayloads {
			break
		}
		next = append(next, existing)
	}
	d.recent = next
}

func (d *Daemon) Recent() []RecentPayload {
	d.mu.Lock()
	defer d.mu.Unlock()
	out := make([]RecentPayload, len(d.recent))
	copy(out, d.recent)
	return out
}

func (d *Daemon) WriteRecent(id string) error {
	d.mu.Lock()
	var text string
	found := false
	for _, item := range d.recent {
		if item.ID == id {
			text = item.Text
			found = true
			break
		}
	}
	if !found {
		d.mu.Unlock()
		return ErrRecentNotFound
	}
	// Set lastClipHash before writing so watchClipboard does not re-push this payload.
	d.lastClipHash = clipboard.HashText(text)
	d.mu.Unlock()

	return d.clip.Write(text)
}
