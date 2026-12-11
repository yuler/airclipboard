package daemon

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

var ErrGuestNotFound = errors.New("guest session not found")

// ErrRelayClose means the relay refused or failed to Close a Guest Channel.
var ErrRelayClose = errors.New("relay could not close guest channel")

type GuestSessionResult struct {
	GuestURL  string `json:"guest_url"`
	ChannelID string `json:"channel_id"`
	Mode      string `json:"mode"`
	ExpiresAt int64  `json:"expires_at"`
}

type activeGuest struct {
	session GuestSessionResult
	cancel  context.CancelFunc
	// ownerToken is held in memory only; after a restart the channel can only Expire.
	ownerToken string
}

func (d *Daemon) CreateGuest(ctx context.Context, mode string, ttlSeconds int, text string) (*GuestSessionResult, error) {
	cfg, _, _, client := d.currentConfig()
	if cfg == nil {
		return nil, ErrNotPaired
	}
	if mode != "write-only" && mode != "read-once" {
		return nil, fmt.Errorf("invalid guest mode %q (expected write-only or read-once)", mode)
	}
	if ttlSeconds <= 0 {
		ttlSeconds = 600
	}
	gCh, gKeyB64, err := crypto.GenerateGuestKeys()
	if err != nil {
		return nil, err
	}
	gKey, err := crypto.DecodeB64URL(gKeyB64)
	if err != nil {
		return nil, err
	}

	var initialEnv *crypto.WireEnvelope
	if mode == "read-once" {
		if text == "" {
			text, err = d.clip.Read()
			if err != nil {
				return nil, err
			}
		}
		if text == "" {
			return nil, errors.New("read-once guest channel requires text or non-empty clipboard")
		}
		env, err := crypto.EncryptEnvelope(gKey, gCh, cfg.SenderID, cfg.DeviceName, text)
		if err != nil {
			return nil, err
		}
		initialEnv = &env
	}

	resp, err := client.RegisterGuest(ctx, transport.GuestCreateRequest{
		ChannelID:  gCh,
		Mode:       mode,
		TTLSeconds: ttlSeconds,
		Envelope:   initialEnv,
	})
	if err != nil {
		return nil, err
	}

	modeShort := "w"
	if mode == "read-once" {
		modeShort = "r"
	}
	guestURL := fmt.Sprintf("%s/guest#c=%s&k=%s&m=%s", strings.TrimRight(cfg.RelayURL, "/"), gCh, gKeyB64, modeShort)
	res := GuestSessionResult{
		GuestURL:  guestURL,
		ChannelID: gCh,
		Mode:      mode,
		ExpiresAt: resp.ExpiresAt,
	}

	var subCancel context.CancelFunc
	var subCtx context.Context
	if mode == "write-only" {
		parent := ctx
		if parent == nil {
			parent = context.Background()
		}
		subCtx, subCancel = context.WithTimeout(parent, time.Duration(ttlSeconds)*time.Second)
	}

	entry := &activeGuest{session: res, cancel: subCancel, ownerToken: resp.OwnerToken}
	d.mu.Lock()
	if d.guests == nil {
		d.guests = make(map[string]*activeGuest)
	}
	d.guests[gCh] = entry
	d.mu.Unlock()

	if mode == "write-only" {
		go func() {
			defer subCancel()
			defer func() {
				d.mu.Lock()
				if d.guests[gCh] == entry {
					delete(d.guests, gCh)
				}
				d.mu.Unlock()
			}()
			transport.SubscribeGuestLoop(subCtx, cfg.RelayURL, resp.OwnerToken, gCh, func(env crypto.WireEnvelope) {
				_ = d.handleIncoming(gKey, gCh, env, "guest")
			}, nil)
		}()
	}

	return &res, nil
}

func (d *Daemon) ListGuests() []GuestSessionResult {
	now := time.Now().UTC().Unix()
	d.mu.Lock()
	defer d.mu.Unlock()
	out := make([]GuestSessionResult, 0, len(d.guests))
	for chID, g := range d.guests {
		if g.session.ExpiresAt > 0 && g.session.ExpiresAt <= now {
			if g.cancel != nil {
				g.cancel()
			}
			delete(d.guests, chID)
			continue
		}
		out = append(out, g.session)
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].ExpiresAt == out[j].ExpiresAt {
			return out[i].ChannelID < out[j].ChannelID
		}
		return out[i].ExpiresAt < out[j].ExpiresAt
	})
	return out
}

// CloseGuest Closes a Guest Channel on the relay (404 counts as success), then
// cancels the local subscription. If the relay call fails the session is kept
// so the caller can retry.
func (d *Daemon) CloseGuest(ctx context.Context, channelID string) error {
	d.mu.Lock()
	g, ok := d.guests[channelID]
	d.mu.Unlock()
	if !ok {
		return ErrGuestNotFound
	}
	if g.ownerToken != "" {
		_, _, _, client := d.currentConfig()
		if client == nil {
			return ErrNotPaired
		}
		if err := client.CloseGuest(ctx, channelID, g.ownerToken); err != nil {
			return fmt.Errorf("%w: %v", ErrRelayClose, err)
		}
	}
	d.mu.Lock()
	if d.guests[channelID] == g {
		delete(d.guests, channelID)
	}
	d.mu.Unlock()
	if g.cancel != nil {
		g.cancel()
	}
	d.emit(Event{Type: "status_changed"})
	return nil
}

func (d *Daemon) cancelAllGuestsLocked() {
	for chID, g := range d.guests {
		if g.cancel != nil {
			g.cancel()
		}
		delete(d.guests, chID)
	}
}
