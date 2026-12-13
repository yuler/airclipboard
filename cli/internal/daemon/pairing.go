package daemon

import (
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"strings"

	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

var (
	ErrInvalidPairingURI = errors.New("invalid pairing uri")
	ErrInvalidConfig     = errors.New("invalid config")
	ErrPortInUse         = errors.New("port already in use")
)

type ConfigUpdateRequest struct {
	DeviceName *string `json:"device_name,omitempty"`
	ListenAddr *string `json:"listen_addr,omitempty"`
	RelayURL   *string `json:"relay_url,omitempty"`
	RelayToken *string `json:"relay_token,omitempty"`
}

type InitRequest struct {
	RelayURL        string   `json:"relay_url,omitempty"`
	RelayToken      string   `json:"relay_token,omitempty"`
	DirectEndpoints []string `json:"direct_endpoints,omitempty"`
	DeviceName      string   `json:"device_name,omitempty"`
	ListenAddr      string   `json:"listen_addr,omitempty"`
}

type PairRequest struct {
	URI        string `json:"uri"`
	DeviceName string `json:"device_name,omitempty"`
	ListenAddr string `json:"listen_addr,omitempty"`
}

func (d *Daemon) Init(req InitRequest) (Status, error) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		return Status{}, err
	}
	sidBytes, err := crypto.RandomBytes(8)
	if err != nil {
		return Status{}, err
	}
	relayURL := strings.TrimRight(strings.TrimSpace(req.RelayURL), "/")
	if relayURL == "" {
		relayURL = config.DefaultRelayURL()
	}
	deviceName := strings.TrimSpace(req.DeviceName)
	if deviceName == "" {
		deviceName, _ = os.Hostname()
		if deviceName == "" {
			deviceName = "airclipboard-device"
		}
	}
	listenAddr := strings.TrimSpace(req.ListenAddr)
	if listenAddr == "" {
		listenAddr = config.DefaultListenAddr
	}

	cfg := &config.Config{
		MasterSecret:    secret,
		RelayURL:        relayURL,
		RelayToken:      req.RelayToken,
		DirectEndpoints: req.DirectEndpoints,
		DeviceName:      deviceName,
		SenderID:        crypto.EncodeB64URL(sidBytes),
		ListenAddr:      listenAddr,
	}
	return d.commitConfigAndRestart(cfg)
}

func (d *Daemon) Pair(req PairRequest) (Status, error) {
	if strings.TrimSpace(req.URI) == "" {
		return Status{}, fmt.Errorf("%w: missing pairing uri", ErrInvalidPairingURI)
	}
	cfg, err := config.ParsePairingURI(req.URI)
	if err != nil {
		return Status{}, fmt.Errorf("%w: %v", ErrInvalidPairingURI, err)
	}
	d.mu.Lock()
	existing := d.cfg
	d.mu.Unlock()

	if strings.TrimSpace(req.DeviceName) != "" {
		cfg.DeviceName = strings.TrimSpace(req.DeviceName)
	} else if existing != nil && existing.DeviceName != "" {
		cfg.DeviceName = existing.DeviceName
	}
	if strings.TrimSpace(req.ListenAddr) != "" {
		cfg.ListenAddr = strings.TrimSpace(req.ListenAddr)
	} else if existing != nil && existing.ListenAddr != "" {
		cfg.ListenAddr = existing.ListenAddr
	}
	return d.commitConfigAndRestart(cfg)
}

func (d *Daemon) PairingURI() (string, error) {
	cfg, _, _, _ := d.currentConfig()
	if cfg == nil {
		return "", ErrNotPaired
	}
	copyCfg := *cfg
	addr := d.DirectAddr()
	if addr == "" {
		addr = cfg.ListenAddr
	}
	autoDirect := config.DirectEndpointsForAddr(addr)
	seen := make(map[string]struct{}, len(autoDirect)+len(cfg.DirectEndpoints))
	merged := make([]string, 0, len(autoDirect)+len(cfg.DirectEndpoints))
	for _, ep := range append(autoDirect, cfg.DirectEndpoints...) {
		trimmed := strings.TrimRight(strings.TrimSpace(ep), "/")
		if trimmed == "" {
			continue
		}
		if _, ok := seen[trimmed]; ok {
			continue
		}
		seen[trimmed] = struct{}{}
		merged = append(merged, trimmed)
	}
	copyCfg.DirectEndpoints = merged
	return copyCfg.PairingURI(), nil
}

func (d *Daemon) UpdateConfig(req ConfigUpdateRequest) (Status, error) {
	cfg, _, _, _ := d.currentConfig()
	if cfg == nil {
		return Status{}, ErrNotPaired
	}
	next := *cfg
	listenChanged := false

	if req.DeviceName != nil {
		name := strings.TrimSpace(*req.DeviceName)
		if name == "" {
			return Status{}, fmt.Errorf("%w: device_name cannot be empty", ErrInvalidConfig)
		}
		next.DeviceName = name
	}
	if req.RelayURL != nil {
		raw := strings.TrimRight(strings.TrimSpace(*req.RelayURL), "/")
		if raw != "" {
			u, err := url.Parse(raw)
			if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
				return Status{}, fmt.Errorf("%w: invalid relay_url", ErrInvalidConfig)
			}
		}
		next.RelayURL = raw
	}
	if req.RelayToken != nil {
		next.RelayToken = strings.TrimSpace(*req.RelayToken)
	}
	if req.ListenAddr != nil {
		addr := strings.TrimSpace(*req.ListenAddr)
		if addr == "" {
			addr = config.DefaultListenAddr
		}
		if _, _, err := net.SplitHostPort(addr); err != nil {
			return Status{}, fmt.Errorf("%w: invalid listen_addr %q", ErrInvalidConfig, addr)
		}
		if addr != cfg.ListenAddr || d.DirectAddr() == "" {
			listenChanged = true
		}
		next.ListenAddr = addr
	}

	if listenChanged {
		// Only pre-check if the requested address differs from the currently bound listener.
		if d.DirectAddr() == "" || next.ListenAddr != cfg.ListenAddr {
			ln, err := net.Listen("tcp", next.ListenAddr)
			if err != nil {
				return Status{}, fmt.Errorf("%w: %s (%v)", ErrPortInUse, next.ListenAddr, err)
			}
			_ = ln.Close()
		}
	}

	return d.commitConfigAndRestart(&next)
}

func (d *Daemon) Reset() (Status, error) {
	cfg, _, _, _ := d.currentConfig()
	if cfg == nil {
		return Status{}, ErrNotPaired
	}
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		return Status{}, err
	}
	sidBytes, err := crypto.RandomBytes(8)
	if err != nil {
		return Status{}, err
	}
	next := *cfg
	next.MasterSecret = secret
	next.SenderID = crypto.EncodeB64URL(sidBytes)
	return d.commitConfigAndRestart(&next)
}

func (d *Daemon) commitConfigAndRestart(cfg *config.Config) (Status, error) {
	if _, _, err := cfg.DerivedKeys(); err != nil {
		return Status{}, err
	}
	d.mu.Lock()
	cfgPath := d.configPath
	d.mu.Unlock()

	if cfgPath != "" {
		if err := config.Save(cfgPath, cfg); err != nil {
			return Status{}, err
		}
	}

	d.mu.Lock()
	if err := d.applyConfigLocked(cfg); err != nil {
		d.mu.Unlock()
		return Status{}, err
	}
	d.mu.Unlock()

	if err := d.restartSyncLoops(); err != nil {
		return Status{}, err
	}
	d.emit(Event{Type: "status_changed"})
	return d.Status(), nil
}
