package config

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

type Group struct {
	ID              string   `json:"id"`
	Name            string   `json:"name"`
	MasterSecret    string   `json:"master_secret,omitempty"`
	RelayURL        string   `json:"relay_url"`
	RelayToken      string   `json:"relay_token,omitempty"`
	DirectEndpoints []string `json:"direct_endpoints,omitempty"`
}

type Config struct {
	MasterSecret       string   `json:"master_secret,omitempty"`
	SecretStore        string   `json:"secret_store,omitempty"`
	RelayURL           string   `json:"relay_url"`
	RelayToken         string   `json:"relay_token,omitempty"`
	DirectEndpoints    []string `json:"direct_endpoints,omitempty"`
	DeviceName         string   `json:"device_name"`
	SenderID           string   `json:"sender_id"`
	ListenAddr         string   `json:"listen_addr,omitempty"`
	GroupName          string   `json:"group_name,omitempty"`
	ActiveGroupID      string   `json:"active_group_id,omitempty"`
	Groups             []Group  `json:"groups,omitempty"`
	AutoBroadcast      bool     `json:"auto_broadcast,omitempty"`
	AutoWriteClipboard *bool    `json:"auto_write_clipboard,omitempty"`
}

func (c *Config) ShouldAutoWriteClipboard() bool {
	if c == nil || c.AutoWriteClipboard == nil {
		return true
	}
	return *c.AutoWriteClipboard
}

// EnsureGroups migrates legacy single-group configs into Groups[] and keeps
// the top-level active channel fields synchronized with the active group.
func (c *Config) EnsureGroups() {
	if c == nil {
		return
	}
	if len(c.Groups) == 0 {
		if c.MasterSecret == "" {
			return
		}
		name := strings.TrimSpace(c.GroupName)
		if name == "" {
			name = "Personal"
		}
		c.GroupName = name
		c.ActiveGroupID = "default"
		c.Groups = []Group{{
			ID:              "default",
			Name:            name,
			MasterSecret:    c.MasterSecret,
			RelayURL:        c.RelayURL,
			RelayToken:      c.RelayToken,
			DirectEndpoints: append([]string(nil), c.DirectEndpoints...),
		}}
		return
	}
	idx := -1
	for i := range c.Groups {
		if c.Groups[i].ID == c.ActiveGroupID {
			idx = i
			break
		}
	}
	if idx < 0 {
		idx = 0
		c.ActiveGroupID = c.Groups[0].ID
	}
	if c.Groups[idx].MasterSecret == "" && c.MasterSecret != "" {
		c.Groups[idx].MasterSecret = c.MasterSecret
	}
	g := c.Groups[idx]
	c.MasterSecret = g.MasterSecret
	c.RelayURL = g.RelayURL
	c.RelayToken = g.RelayToken
	c.DirectEndpoints = append([]string(nil), g.DirectEndpoints...)
	if strings.TrimSpace(g.Name) != "" {
		c.GroupName = g.Name
	} else if strings.TrimSpace(c.GroupName) == "" {
		c.GroupName = "Personal"
		c.Groups[idx].Name = c.GroupName
	}
}

func DefaultConfigPath() (string, error) {
	if p := os.Getenv("AIRCLIPBOARD_CONFIG"); p != "" {
		return p, nil
	}
	dir, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "airclipboard", "config.json"), nil
}

func DefaultSocketPath() (string, error) {
	if p := os.Getenv("AIRCLIPBOARD_SOCKET"); p != "" {
		return p, nil
	}
	if xdg := os.Getenv("XDG_STATE_HOME"); xdg != "" {
		return filepath.Join(xdg, "airclipboard", "daemon.sock"), nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(home, ".local", "state", "airclipboard", "daemon.sock"), nil
}

// Load reads the config at path and resolves the Master Secret from the
// store named by secret_store (see secretstore.go).
func Load(path string) (*Config, error) {
	return load(path, platformKeychain)
}

func load(path string, keychain SecretStore) (*Config, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var cfg Config
	if err := json.Unmarshal(raw, &cfg); err != nil {
		return nil, err
	}
	if err := resolveSecret(path, &cfg, keychain); err != nil {
		return nil, err
	}
	if cfg.MasterSecret == "" {
		return nil, errors.New("config missing master_secret")
	}
	if cfg.ListenAddr == "" {
		cfg.ListenAddr = DefaultListenAddr
	}
	cfg.EnsureGroups()
	return &cfg, nil
}

// Save writes cfg to path. On macOS the Master Secret goes to the login
// Keychain unless AIRCLIPBOARD_SECRET_STORE=file is set or the Keychain write
// fails; then it is written to the 0600 file. Save sets cfg.SecretStore to
// the store it used.
func Save(path string, cfg *Config) error {
	return save(path, cfg, platformKeychain)
}

func save(path string, cfg *Config, keychain SecretStore) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	onDisk, err := storeSecret(path, cfg, keychain)
	if err != nil {
		return err
	}
	data, err := json.MarshalIndent(onDisk, "", "  ")
	if err != nil {
		return err
	}
	return writeFileAtomic(path, data, 0o600)
}

func writeFileAtomic(path string, data []byte, perm os.FileMode) error {
	dir := filepath.Dir(path)
	tmp, err := os.CreateTemp(dir, ".config-*.tmp")
	if err != nil {
		return err
	}
	tmpPath := tmp.Name()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpPath)
		}
	}()
	if err := tmp.Chmod(perm); err != nil {
		_ = tmp.Close()
		return err
	}
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Rename(tmpPath, path); err != nil {
		return err
	}
	cleanup = false
	return nil
}

func (c *Config) DerivedKeys() (channelID string, encKey []byte, err error) {
	ms, err := crypto.DecodeB64URL(c.MasterSecret)
	if err != nil {
		return "", nil, fmt.Errorf("invalid master_secret: %w", err)
	}
	return crypto.DeriveKeys(ms)
}

func (c *Config) PairingURI() string {
	q := url.Values{}
	q.Set("v", "1")
	q.Set("s", c.MasterSecret)
	q.Set("r", strings.TrimRight(c.RelayURL, "/"))
	for _, d := range c.DirectEndpoints {
		if trimmed := strings.TrimRight(strings.TrimSpace(d), "/"); trimmed != "" {
			q.Add("d", trimmed)
		}
	}
	if c.RelayToken != "" {
		q.Set("t", c.RelayToken)
	}
	if name := strings.TrimSpace(c.DeviceName); name != "" {
		q.Set("n", name)
	}
	if gName := strings.TrimSpace(c.GroupName); gName != "" {
		q.Set("g", gName)
	}
	return "airclipboard://pair?" + q.Encode()
}

func ParsePairingURI(rawURI string) (*Config, error) {
	u, err := url.Parse(strings.TrimSpace(rawURI))
	if err != nil {
		return nil, err
	}
	if u.Scheme != "airclipboard" || u.Host != "pair" {
		return nil, errors.New("invalid pairing URI: expected airclipboard://pair")
	}
	q := u.Query()
	if q.Get("v") != "1" {
		return nil, fmt.Errorf("unsupported pairing URI version: %q", q.Get("v"))
	}
	secret := q.Get("s")
	ms, err := crypto.DecodeB64URL(secret)
	if err != nil || len(ms) != crypto.KeyBytes {
		return nil, errors.New("invalid master secret in pairing URI")
	}
	relayURL := strings.TrimRight(q.Get("r"), "/")
	if relayURL == "" {
		return nil, errors.New("missing relay URL in pairing URI")
	}
	host, _ := os.Hostname()
	if host == "" {
		host = "airclipboard-device"
	}
	sidBytes, err := crypto.RandomBytes(8)
	if err != nil {
		return nil, err
	}
	groupName := strings.TrimSpace(q.Get("g"))
	if groupName == "" {
		groupName = strings.TrimSpace(q.Get("n"))
	}
	if groupName == "" {
		groupName = "Personal"
	}
	cfg := &Config{
		MasterSecret:    secret,
		RelayURL:        relayURL,
		RelayToken:      q.Get("t"),
		DirectEndpoints: q["d"],
		DeviceName:      host,
		SenderID:        crypto.EncodeB64URL(sidBytes),
		ListenAddr:      ":47890",
		GroupName:       groupName,
	}
	cfg.EnsureGroups()
	return cfg, nil
}
