package daemon

import (
	"crypto/subtle"
	"encoding/json"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

const (
	wsSendBuffer       = 32
	wsWriteWait        = 5 * time.Second
	wsPingPeriod       = 30 * time.Second
	wsPongWait         = 65 * time.Second
	maxDirectWSClients = 32
)

var directWSUpgrader = websocket.Upgrader{
	ReadBufferSize:  4096,
	WriteBufferSize: 4096,
	CheckOrigin:     func(r *http.Request) bool { return true },
}

type wsClient struct {
	conn      *websocket.Conn
	send      chan []byte
	closeOnce sync.Once
}

func (c *wsClient) closeSend() {
	c.closeOnce.Do(func() {
		close(c.send)
	})
}

type wsHub struct {
	mu      sync.Mutex
	clients map[*wsClient]struct{}
}

func newWSHub() *wsHub {
	return &wsHub{
		clients: make(map[*wsClient]struct{}),
	}
}

func (h *wsHub) register(conn *websocket.Conn) *wsClient {
	c := &wsClient{
		conn: conn,
		send: make(chan []byte, wsSendBuffer),
	}
	h.mu.Lock()
	h.clients[c] = struct{}{}
	h.mu.Unlock()
	return c
}

func (h *wsHub) unregister(c *wsClient) {
	h.mu.Lock()
	delete(h.clients, c)
	h.mu.Unlock()
	c.closeSend()
}

func (h *wsHub) Count() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	return len(h.clients)
}

func (h *wsHub) BroadcastEnvelope(env crypto.WireEnvelope) {
	if h == nil {
		return
	}
	h.mu.Lock()
	if len(h.clients) == 0 {
		h.mu.Unlock()
		return
	}
	h.mu.Unlock()

	data, err := json.Marshal(env)
	if err != nil {
		return
	}

	h.mu.Lock()
	var dropped []*wsClient
	for c := range h.clients {
		select {
		case c.send <- data:
		default:
			delete(h.clients, c)
			dropped = append(dropped, c)
		}
	}
	h.mu.Unlock()

	for _, c := range dropped {
		c.closeSend()
		_ = c.conn.Close()
	}
}

func (h *wsHub) CloseAll() {
	if h == nil {
		return
	}
	h.mu.Lock()
	all := make([]*wsClient, 0, len(h.clients))
	for c := range h.clients {
		all = append(all, c)
		delete(h.clients, c)
	}
	h.mu.Unlock()

	for _, c := range all {
		c.closeSend()
		_ = c.conn.Close()
	}
}

func (h *wsHub) serveConn(conn *websocket.Conn) {
	c := h.register(conn)

	writerDone := make(chan struct{})
	go func() {
		defer close(writerDone)
		ticker := time.NewTicker(wsPingPeriod)
		defer ticker.Stop()

		for {
			select {
			case msg, ok := <-c.send:
				_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
				if !ok {
					_ = conn.WriteMessage(websocket.CloseMessage, []byte{})
					return
				}
				if err := conn.WriteMessage(websocket.TextMessage, msg); err != nil {
					return
				}
			case <-ticker.C:
				_ = conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
				if err := conn.WriteMessage(websocket.PingMessage, nil); err != nil {
					return
				}
			}
		}
	}()

	conn.SetReadLimit(maxBodyBytes)
	_ = conn.SetReadDeadline(time.Now().Add(wsPongWait))
	conn.SetPongHandler(func(string) error {
		_ = conn.SetReadDeadline(time.Now().Add(wsPongWait))
		return nil
	})

	for {
		if _, _, err := conn.ReadMessage(); err != nil {
			break
		}
	}

	h.unregister(c)
	_ = conn.Close()
	<-writerDone
}

func (d *Daemon) handleDirectWS(w http.ResponseWriter, r *http.Request) {
	cfg, chID, _, _ := d.currentConfig()
	if cfg == nil || chID == "" {
		http.Error(w, ErrNotPaired.Error(), http.StatusConflict)
		return
	}
	provided := r.Header.Get("X-Airclipboard-Channel")
	if provided == "" {
		provided = r.URL.Query().Get("channel")
	}
	if len(provided) != len(chID) || subtle.ConstantTimeCompare([]byte(provided), []byte(chID)) != 1 {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}

	if d.wsHub.Count() >= maxDirectWSClients {
		http.Error(w, "too many websocket connections", http.StatusServiceUnavailable)
		return
	}

	conn, err := directWSUpgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	d.wsHub.serveConn(conn)
}
