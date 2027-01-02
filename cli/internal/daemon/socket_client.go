package daemon

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

type SocketClient struct {
	socketPath string
	httpClient *http.Client
}

func NewSocketClient(socketPath string) *SocketClient {
	return &SocketClient{
		socketPath: socketPath,
		httpClient: &http.Client{
			Timeout:       5 * time.Second,
			CheckRedirect: noRedirectPolicy,
			Transport: &http.Transport{
				DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
					var d net.Dialer
					return d.DialContext(ctx, "unix", socketPath)
				},
			},
		},
	}
}

func (c *SocketClient) doJSON(ctx context.Context, method, path string, reqBody, out any) error {
	var r io.Reader
	if reqBody != nil {
		raw, err := json.Marshal(reqBody)
		if err != nil {
			return err
		}
		r = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, "http://daemon"+path, r)
	if err != nil {
		return err
	}
	if reqBody != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNoContent {
		return nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return fmt.Errorf("daemon returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
	}
	if out != nil {
		return json.NewDecoder(resp.Body).Decode(out)
	}
	return nil
}

func (c *SocketClient) Status(ctx context.Context) (*Status, error) {
	var st Status
	if err := c.doJSON(ctx, http.MethodGet, "/status", nil, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

func (c *SocketClient) Init(ctx context.Context, req InitRequest) (*Status, error) {
	var st Status
	if err := c.doJSON(ctx, http.MethodPost, "/init", req, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

func (c *SocketClient) Pair(ctx context.Context, uri string) (*Status, error) {
	var st Status
	if err := c.doJSON(ctx, http.MethodPost, "/pair", PairRequest{URI: uri}, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

func (c *SocketClient) PairingURI(ctx context.Context) (string, error) {
	var out struct {
		PairingURI string `json:"pairing_uri"`
	}
	if err := c.doJSON(ctx, http.MethodGet, "/pairing-uri", nil, &out); err != nil {
		return "", err
	}
	return out.PairingURI, nil
}

func (c *SocketClient) Reset(ctx context.Context) (*Status, error) {
	var st Status
	if err := c.doJSON(ctx, http.MethodPost, "/reset", nil, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

func (c *SocketClient) UpdateConfig(ctx context.Context, req ConfigUpdateRequest) (*Status, error) {
	var st Status
	if err := c.doJSON(ctx, http.MethodPost, "/config", req, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

type PullResult struct {
	Payload *crypto.PlaintextPayload `json:"payload"`
	Route   string                   `json:"route"`
}

func (c *SocketClient) Pull(ctx context.Context) (*PullResult, error) {
	var res PullResult
	if err := c.doJSON(ctx, http.MethodPost, "/pull", nil, &res); err != nil {
		return nil, err
	}
	if res.Payload == nil {
		return nil, nil
	}
	return &res, nil
}

func (c *SocketClient) Push(ctx context.Context, text string) (*transport.PushResult, error) {
	var res transport.PushResult
	if err := c.doJSON(ctx, http.MethodPost, "/push", map[string]string{"text": text}, &res); err != nil {
		return nil, err
	}
	return &res, nil
}

func (c *SocketClient) PushBatch(ctx context.Context, paths []string) (*BatchPushResult, error) {
	var res BatchPushResult
	longClient := &http.Client{
		Timeout:       5 * time.Minute,
		Transport:     c.httpClient.Transport,
		CheckRedirect: noRedirectPolicy,
	}
	raw, err := json.Marshal(map[string]any{"paths": paths})
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "http://daemon/push-batch", bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := longClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return nil, fmt.Errorf("daemon returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
	}
	if err := json.NewDecoder(resp.Body).Decode(&res); err != nil {
		return nil, err
	}
	return &res, nil
}

func (c *SocketClient) SaveBatch(ctx context.Context, batchID, dir string) (*BatchSaveResult, error) {
	if !crypto.ValidBlobID(batchID) {
		return nil, fmt.Errorf("%w: invalid batch_id", ErrInvalidConfig)
	}
	var res BatchSaveResult
	longClient := &http.Client{
		Timeout:       5 * time.Minute,
		Transport:     c.httpClient.Transport,
		CheckRedirect: noRedirectPolicy,
	}
	raw, err := json.Marshal(map[string]string{"dir": dir})
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "http://daemon/recent/batch/"+url.PathEscape(batchID)+"/save", bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := longClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return nil, fmt.Errorf("daemon returned %d: %s", resp.StatusCode, strings.TrimSpace(string(msg)))
	}
	if err := json.NewDecoder(resp.Body).Decode(&res); err != nil {
		return nil, err
	}
	return &res, nil
}

func (c *SocketClient) Pause(ctx context.Context) (*Status, error) {
	var st Status
	if err := c.doJSON(ctx, http.MethodPost, "/pause", nil, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

func (c *SocketClient) Resume(ctx context.Context) (*Status, error) {
	var st Status
	if err := c.doJSON(ctx, http.MethodPost, "/resume", nil, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

func (c *SocketClient) Recent(ctx context.Context) ([]RecentPayload, error) {
	var items []RecentPayload
	if err := c.doJSON(ctx, http.MethodGet, "/recent", nil, &items); err != nil {
		return nil, err
	}
	return items, nil
}

func (c *SocketClient) WriteRecent(ctx context.Context, id string) error {
	return c.doJSON(ctx, http.MethodPost, "/recent/"+url.PathEscape(id)+"/write", nil, nil)
}

func (c *SocketClient) ListGuests(ctx context.Context) ([]GuestSessionResult, error) {
	var items []GuestSessionResult
	if err := c.doJSON(ctx, http.MethodGet, "/guest", nil, &items); err != nil {
		return nil, err
	}
	return items, nil
}

func (c *SocketClient) CloseGuest(ctx context.Context, channelID string) error {
	return c.doJSON(ctx, http.MethodDelete, "/guest/"+url.PathEscape(channelID), nil, nil)
}

func (c *SocketClient) CreateGuest(ctx context.Context, mode string, ttlSeconds int, text string) (*GuestSessionResult, error) {
	var res GuestSessionResult
	err := c.doJSON(ctx, http.MethodPost, "/guest", map[string]any{
		"mode":        mode,
		"ttl_seconds": ttlSeconds,
		"text":        text,
	}, &res)
	if err != nil {
		return nil, err
	}
	return &res, nil
}
