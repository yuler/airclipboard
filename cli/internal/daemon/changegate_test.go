package daemon

import (
	"context"
	"sync/atomic"
	"testing"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

// countingClip is a clipboard with a manual change counter that records reads.
type countingClip struct {
	*clipboard.MemoryProvider
	count atomic.Int64
	reads atomic.Int64
}

func (c *countingClip) Read() (string, error) {
	c.reads.Add(1)
	return c.MemoryProvider.Read()
}

func (c *countingClip) ChangeCount() int64 { return c.count.Load() }

func TestWatcherSkipsReadsWhenChangeCountIsUnchanged(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{MasterSecret: secret, DeviceName: "Mac", SenderID: "s-mac", AutoBroadcast: true}
	clip := &countingClip{MemoryProvider: clipboard.NewMemoryProvider("same")}
	d, err := New(cfg, clip, "")
	if err != nil {
		t.Fatal(err)
	}
	d.paused.Store(true) // paused ticks must not read either

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go d.watchClipboard(ctx)

	time.Sleep(1200 * time.Millisecond) // two ticks while paused
	d.paused.Store(false)
	time.Sleep(1100 * time.Millisecond) // two ticks, count unchanged
	if got := clip.reads.Load(); got != 1 {
		t.Fatalf("reads with unchanged count = %d, want 1 (initial only)", got)
	}

	clip.count.Add(1)
	time.Sleep(1100 * time.Millisecond) // two ticks, one change
	if got := clip.reads.Load(); got != 2 {
		t.Fatalf("reads after one change = %d, want 2", got)
	}
}
