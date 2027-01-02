package transport

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/gorilla/websocket"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func BuildWSURL(relayURL, channelID, token string) (string, error) {
	u, err := url.Parse(strings.TrimRight(relayURL, "/"))
	if err != nil {
		return "", err
	}
	switch u.Scheme {
	case "https":
		u.Scheme = "wss"
	case "http":
		u.Scheme = "ws"
	case "ws", "wss":
	default:
		return "", fmt.Errorf("unsupported relay scheme: %s", u.Scheme)
	}
	u.Path = strings.TrimRight(u.Path, "/") + "/v1/channels/" + channelID + "/ws"
	if token != "" {
		q := u.Query()
		q.Set("token", token)
		u.RawQuery = q.Encode()
	}
	return u.String(), nil
}

// SubscribeLoop maintains a persistent WebSocket to the relay channel with exponential backoff.
func SubscribeLoop(
	ctx context.Context,
	relayURL, relayToken, channelID string,
	onEnvelope func(crypto.WireEnvelope),
	onConnected func(bool),
) {
	subscribeLoop(ctx, relayURL, relayToken, channelID, nil, onEnvelope, onConnected)
}

// SubscribeGuestLoop subscribes to a Guest Channel WebSocket using the owner token
// in X-Airclipboard-Owner-Token (and without sending the relay token).
func SubscribeGuestLoop(
	ctx context.Context,
	relayURL, ownerToken, channelID string,
	onEnvelope func(crypto.WireEnvelope),
	onConnected func(bool),
) {
	var extra http.Header
	if ownerToken != "" {
		extra = http.Header{"X-Airclipboard-Owner-Token": []string{ownerToken}}
	}
	subscribeLoop(ctx, relayURL, "", channelID, extra, onEnvelope, onConnected)
}

func subscribeLoop(
	ctx context.Context,
	relayURL, relayToken, channelID string,
	extraHeaders http.Header,
	onEnvelope func(crypto.WireEnvelope),
	onConnected func(bool),
) {
	backoff := time.Second
	const maxBackoff = 15 * time.Second

	for {
		if ctx.Err() != nil {
			return
		}
		// Never put relayToken in the query string when connecting from Go;
		// send it exclusively via Authorization: Bearer header so reverse proxies
		// and access logs do not record it.
		wsURL, err := BuildWSURL(relayURL, channelID, "")
		if err != nil {
			return
		}

		headers := http.Header{}
		for k, vals := range extraHeaders {
			for _, v := range vals {
				headers.Add(k, v)
			}
		}
		if relayToken != "" {
			headers.Set("Authorization", "Bearer "+relayToken)
		}

		conn, _, err := websocket.DefaultDialer.DialContext(ctx, wsURL, headers)
		if err != nil {
			if onConnected != nil {
				onConnected(false)
			}
			select {
			case <-ctx.Done():
				return
			case <-time.After(backoff):
			}
			backoff = min(backoff*2, maxBackoff)
			continue
		}

		connectedAt := time.Now()
		const (
			wsReadWait   = 75 * time.Second
			wsPingPeriod = 30 * time.Second
		)
		conn.SetReadLimit(crypto.MaxEnvelopeBytes)
		_ = conn.SetReadDeadline(time.Now().Add(wsReadWait))
		conn.SetPongHandler(func(string) error {
			_ = conn.SetReadDeadline(time.Now().Add(wsReadWait))
			return nil
		})
		conn.SetPingHandler(func(appData string) error {
			_ = conn.SetReadDeadline(time.Now().Add(wsReadWait))
			return conn.WriteControl(websocket.PongMessage, []byte(appData), time.Now().Add(5*time.Second))
		})
		if onConnected != nil {
			onConnected(true)
		}

		// Close connection when context is cancelled and send periodic pings.
		done := make(chan struct{})
		go func() {
			ticker := time.NewTicker(wsPingPeriod)
			defer ticker.Stop()
			for {
				select {
				case <-ctx.Done():
					_ = conn.Close()
					return
				case <-done:
					return
				case <-ticker.C:
					if err := conn.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second)); err != nil {
						_ = conn.Close()
						return
					}
				}
			}
		}()

		for {
			_, data, err := conn.ReadMessage()
			if err != nil {
				break
			}
			_ = conn.SetReadDeadline(time.Now().Add(wsReadWait))
			var env crypto.WireEnvelope
			if err := json.Unmarshal(data, &env); err == nil && env.V == crypto.ProtocolVersion {
				if onEnvelope != nil {
					onEnvelope(env)
				}
			}
		}

		close(done)
		_ = conn.Close()
		if onConnected != nil {
			onConnected(false)
		}

		if time.Since(connectedAt) >= 5*time.Second {
			backoff = time.Second
		} else {
			backoff = min(backoff*2, maxBackoff)
		}

		select {
		case <-ctx.Done():
			return
		case <-time.After(backoff):
		}
	}
}
