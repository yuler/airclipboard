package daemon

import (
	"errors"
	"fmt"
	"os"
	"strings"

	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

var ErrInvalidPairingURI = errors.New("invalid pairing uri")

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
		relayURL = "http://127.0.0.1:8080"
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
		listenAddr = ":47890"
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
	return cfg.PairingURI(), nil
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
