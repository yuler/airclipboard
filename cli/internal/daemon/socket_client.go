package daemon

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
)

type SocketClient struct {
	socketPath string
	httpClient *http.Client
}

func NewSocketClient(socketPath string) *SocketClient {
	return &SocketClient{
		socketPath: socketPath,
		httpClient: &http.Client{
			Timeout: 5 * time.Second,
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
