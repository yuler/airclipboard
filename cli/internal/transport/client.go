package transport

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

const (
	DirectTimeout           = 150 * time.Millisecond
	DirectMediaTimeout      = 3 * time.Second
	RelayTimeout            = 15 * time.Second
	maxEnvelopeResponseSize = crypto.MaxEnvelopeBytes + 64*1024
	maxHistoryResponseSize  = 40 * 1024 * 1024
	maxGuestResponseSize    = 64 * 1024
)

func noRedirect(*http.Request, []*http.Request) error {
	return http.ErrUseLastResponse
}

type Client struct {
	RelayURL        string
	RelayToken      string
	DirectEndpoints []string
	DirectClient    *http.Client
	RelayClient     *http.Client
}

func NewClient(relayURL, relayToken string, directEndpoints []string) *Client {
	return &Client{
		RelayURL:        strings.TrimRight(relayURL, "/"),
		RelayToken:      relayToken,
		DirectEndpoints: directEndpoints,
		DirectClient:    &http.Client{Timeout: DirectTimeout, CheckRedirect: noRedirect},
		RelayClient:     &http.Client{Timeout: RelayTimeout, CheckRedirect: noRedirect},
	}
}

type PushResult struct {
	DirectOK         int    `json:"direct_ok"`
	RelayOK          bool   `json:"relay_ok"`
	RelaySubscribers *int   `json:"relay_subscribers,omitempty"`
	Route            string `json:"route"`
	DeliveredCount   int    `json:"delivered_count"`
	Queued           bool   `json:"queued,omitempty"`
}

func (c *Client) Push(ctx context.Context, channelID string, env crypto.WireEnvelope) (PushResult, error) {
	body, err := json.Marshal(env)
	if err != nil {
		return PushResult{}, err
	}

	var (
		wg               sync.WaitGroup
		mu               sync.Mutex
		directOK         int
		relayOK          bool
		relaySubscribers *int
		relayErr         error
	)

	// Push to all Direct Endpoints in parallel (150ms timeout for text, 3s for media).
	directTO := DirectTimeout
	if len(body) > crypto.MaxTextBytes {
		directTO = DirectMediaTimeout
	}
	for _, ep := range c.DirectEndpoints {
		ep = strings.TrimRight(strings.TrimSpace(ep), "/")
		if ep == "" {
			continue
		}
		wg.Add(1)
		go func(endpoint string) {
			defer wg.Done()
			dCtx, cancel := context.WithTimeout(ctx, directTO)
			defer cancel()
			req, err := http.NewRequestWithContext(dCtx, http.MethodPost, endpoint+"/push", bytes.NewReader(body))
			if err != nil {
				return
			}
			req.Header.Set("Content-Type", "application/json")
			client := c.DirectClient
			if directTO > DirectTimeout {
				client = &http.Client{
					Timeout:       directTO,
					Transport:     c.DirectClient.Transport,
					CheckRedirect: noRedirect,
				}
			}
			resp, err := client.Do(req)
			if err != nil {
				return
			}
			defer resp.Body.Close()
			if resp.StatusCode >= 200 && resp.StatusCode < 300 {
				mu.Lock()
				directOK++
				mu.Unlock()
			}
		}(ep)
	}

	// Also push to Relay so sleeping / off-LAN desktops catch up (deduped via env.ID).
	if c.RelayURL != "" {
		wg.Add(1)
		go func() {
			defer wg.Done()
			rCtx, cancel := context.WithTimeout(ctx, RelayTimeout)
			defer cancel()
			url := fmt.Sprintf("%s/v1/channels/%s", c.RelayURL, channelID)
			req, err := http.NewRequestWithContext(rCtx, http.MethodPost, url, bytes.NewReader(body))
			if err != nil {
				mu.Lock()
				relayErr = err
				mu.Unlock()
				return
			}
			req.Header.Set("Content-Type", "application/json")
			if c.RelayToken != "" {
				req.Header.Set("Authorization", "Bearer "+c.RelayToken)
			}
			resp, err := c.RelayClient.Do(req)
			if err != nil {
				mu.Lock()
				relayErr = err
				mu.Unlock()
				return
			}
			defer resp.Body.Close()
			if resp.StatusCode >= 200 && resp.StatusCode < 300 {
				var pushResp struct {
					Subscribers *int `json:"subscribers"`
				}
				_ = json.NewDecoder(io.LimitReader(resp.Body, 4096)).Decode(&pushResp)
				mu.Lock()
				relayOK = true
				relaySubscribers = pushResp.Subscribers
				mu.Unlock()
			} else {
				msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
				mu.Lock()
				relayErr = fmt.Errorf("relay returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
				mu.Unlock()
			}
		}()
	}

	wg.Wait()

	res := PushResult{
		DirectOK:         directOK,
		RelayOK:          relayOK,
		RelaySubscribers: relaySubscribers,
	}
	switch {
	case directOK > 0 && relayOK:
		res.Route = "direct+relay"
	case directOK > 0:
		res.Route = "direct"
	case relayOK:
		res.Route = "relay"
	default:
		if relayErr != nil {
			return res, relayErr
		}
		return res, errors.New("no reachable direct endpoint or relay")
	}
	return res, nil
}

func (c *Client) Pull(ctx context.Context, channelID string, burn bool) (*crypto.WireEnvelope, string, error) {
	// Level 1 & 2: probe Direct Endpoints first.
	for _, ep := range c.DirectEndpoints {
		ep = strings.TrimRight(strings.TrimSpace(ep), "/")
		if ep == "" {
			continue
		}
		dCtx, cancel := context.WithTimeout(ctx, DirectTimeout)
		req, err := http.NewRequestWithContext(dCtx, http.MethodGet, ep+"/latest", nil)
		if err != nil {
			cancel()
			continue
		}
		resp, err := c.DirectClient.Do(req)
		if err != nil {
			cancel()
			continue
		}
		if resp.StatusCode == http.StatusOK {
			var env crypto.WireEnvelope
			err := json.NewDecoder(io.LimitReader(resp.Body, maxEnvelopeResponseSize)).Decode(&env)
			resp.Body.Close()
			cancel()
			if err == nil && env.V == crypto.ProtocolVersion {
				return &env, "direct", nil
			}
			continue
		}
		resp.Body.Close()
		cancel()
	}

	// Level 3: fallback to Relay.
	if c.RelayURL == "" {
		return nil, "", errors.New("relay URL not configured and no direct endpoint responded")
	}
	rCtx, cancel := context.WithTimeout(ctx, RelayTimeout)
	defer cancel()
	url := fmt.Sprintf("%s/v1/channels/%s", c.RelayURL, channelID)
	if burn {
		url += "?burn=1"
	}
	req, err := http.NewRequestWithContext(rCtx, http.MethodGet, url, nil)
	if err != nil {
		return nil, "", err
	}
	if c.RelayToken != "" {
		req.Header.Set("Authorization", "Bearer "+c.RelayToken)
	}
	resp, err := c.RelayClient.Do(req)
	if err != nil {
		return nil, "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNoContent {
		return nil, "relay", nil
	}
	if resp.StatusCode != http.StatusOK {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return nil, "", fmt.Errorf("relay returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
	}
	var env crypto.WireEnvelope
	if err := json.NewDecoder(io.LimitReader(resp.Body, maxEnvelopeResponseSize)).Decode(&env); err != nil {
		return nil, "", err
	}
	return &env, "relay", nil
}

type historyResponse struct {
	Items []crypto.WireEnvelope `json:"items"`
}

func (c *Client) FetchHistory(ctx context.Context, channelID string) ([]crypto.WireEnvelope, string, error) {
	// Probe Direct Endpoints first.
	for _, ep := range c.DirectEndpoints {
		ep = strings.TrimRight(strings.TrimSpace(ep), "/")
		if ep == "" {
			continue
		}
		dCtx, cancel := context.WithTimeout(ctx, DirectTimeout)
		req, err := http.NewRequestWithContext(dCtx, http.MethodGet, ep+"/history", nil)
		if err != nil {
			cancel()
			continue
		}
		resp, err := c.DirectClient.Do(req)
		if err != nil {
			cancel()
			continue
		}
		if resp.StatusCode == http.StatusOK {
			var hr historyResponse
			err := json.NewDecoder(io.LimitReader(resp.Body, maxHistoryResponseSize)).Decode(&hr)
			resp.Body.Close()
			cancel()
			if err == nil {
				return hr.Items, "direct", nil
			}
			continue
		}
		resp.Body.Close()
		cancel()
	}

	if c.RelayURL == "" {
		return nil, "", errors.New("relay URL not configured and no direct endpoint responded")
	}
	rCtx, cancel := context.WithTimeout(ctx, RelayTimeout)
	defer cancel()
	u := fmt.Sprintf("%s/v1/channels/%s/history", c.RelayURL, channelID)
	req, err := http.NewRequestWithContext(rCtx, http.MethodGet, u, nil)
	if err != nil {
		return nil, "", err
	}
	if c.RelayToken != "" {
		req.Header.Set("Authorization", "Bearer "+c.RelayToken)
	}
	resp, err := c.RelayClient.Do(req)
	if err != nil {
		return nil, "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNoContent || resp.StatusCode == http.StatusNotFound {
		return nil, "relay", nil
	}
	if resp.StatusCode != http.StatusOK {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return nil, "", fmt.Errorf("relay returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
	}
	var hr historyResponse
	if err := json.NewDecoder(io.LimitReader(resp.Body, maxHistoryResponseSize)).Decode(&hr); err != nil {
		return nil, "", err
	}
	return hr.Items, "relay", nil
}

func (c *Client) DeleteHistoryItem(ctx context.Context, channelID, itemID string) error {
	if c.RelayURL == "" {
		return nil
	}
	rCtx, cancel := context.WithTimeout(ctx, RelayTimeout)
	defer cancel()
	u := fmt.Sprintf("%s/v1/channels/%s/history/%s", c.RelayURL, channelID, url.PathEscape(itemID))
	req, err := http.NewRequestWithContext(rCtx, http.MethodDelete, u, nil)
	if err != nil {
		return err
	}
	if c.RelayToken != "" {
		req.Header.Set("Authorization", "Bearer "+c.RelayToken)
	}
	resp, err := c.RelayClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 200 && resp.StatusCode < 300 || resp.StatusCode == http.StatusNotFound {
		return nil
	}
	msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
	return fmt.Errorf("relay delete returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
}

func (c *Client) ClearHistory(ctx context.Context, channelID string) error {
	if c.RelayURL == "" {
		return nil
	}
	rCtx, cancel := context.WithTimeout(ctx, RelayTimeout)
	defer cancel()
	u := fmt.Sprintf("%s/v1/channels/%s/history", c.RelayURL, channelID)
	req, err := http.NewRequestWithContext(rCtx, http.MethodDelete, u, nil)
	if err != nil {
		return err
	}
	if c.RelayToken != "" {
		req.Header.Set("Authorization", "Bearer "+c.RelayToken)
	}
	resp, err := c.RelayClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 200 && resp.StatusCode < 300 || resp.StatusCode == http.StatusNotFound {
		return nil
	}
	msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
	return fmt.Errorf("relay clear returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
}

type GuestCreateRequest struct {
	ChannelID  string               `json:"channel_id"`
	Mode       string               `json:"mode"`
	TTLSeconds int                  `json:"ttl_seconds"`
	Envelope   *crypto.WireEnvelope `json:"envelope,omitempty"`
}

type GuestCreateResponse struct {
	OK        bool   `json:"ok"`
	ChannelID string `json:"channel_id"`
	Mode      string `json:"mode"`
	ExpiresAt int64  `json:"expires_at"`
	// OwnerToken proves ownership for CloseGuest. Returned once by the relay; keep in memory only.
	OwnerToken string `json:"owner_token"`
}

func (c *Client) RegisterGuest(ctx context.Context, reqBody GuestCreateRequest) (*GuestCreateResponse, error) {
	if c.RelayURL == "" {
		return nil, errors.New("relay URL is required for guest channels")
	}
	raw, err := json.Marshal(reqBody)
	if err != nil {
		return nil, err
	}
	rCtx, cancel := context.WithTimeout(ctx, RelayTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(rCtx, http.MethodPost, c.RelayURL+"/v1/guest", bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	if c.RelayToken != "" {
		req.Header.Set("Authorization", "Bearer "+c.RelayToken)
	}
	resp, err := c.RelayClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusCreated && resp.StatusCode != http.StatusOK {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return nil, fmt.Errorf("relay guest register returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
	}
	var out GuestCreateResponse
	if err := json.NewDecoder(io.LimitReader(resp.Body, maxGuestResponseSize)).Decode(&out); err != nil {
		return nil, err
	}
	return &out, nil
}

// CloseGuest asks the relay to Close a Guest Channel. A 404 (already Expired,
// Burned, or Closed) is treated as success.
func (c *Client) CloseGuest(ctx context.Context, channelID, ownerToken string) error {
	if c.RelayURL == "" {
		return errors.New("relay URL is required for guest channels")
	}
	rCtx, cancel := context.WithTimeout(ctx, RelayTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(rCtx, http.MethodDelete, c.RelayURL+"/v1/guest/"+url.PathEscape(channelID), nil)
	if err != nil {
		return err
	}
	req.Header.Set("X-Airclipboard-Owner-Token", ownerToken)
	resp, err := c.RelayClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	switch resp.StatusCode {
	case http.StatusNoContent, http.StatusOK, http.StatusNotFound:
		return nil
	}
	msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
	return fmt.Errorf("relay guest close returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
}
