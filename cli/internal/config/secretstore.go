package config

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// Values of Config.SecretStore. A config without secret_store is treated as
// SecretStoreFile, so configs written before the Keychain existed still load.
const (
	SecretStoreKeychain = "keychain"
	SecretStoreFile     = "file"
)

// KeychainService is the generic-password service name for the Master Secret.
// The account is the absolute config file path.
const KeychainService = "dev.yuler.airclipboard"

// SecretStoreEnv set to "file" makes Save keep the Master Secret in the file.
const SecretStoreEnv = "AIRCLIPBOARD_SECRET_STORE"

var ErrSecretNotFound = errors.New("secret not found")

// SecretStore holds Master Secrets keyed by account (the config file path).
// Get returns ErrSecretNotFound when there is no item. Errors must never
// contain the secret.
type SecretStore interface {
	Get(account string) (string, error)
	Set(account, secret string) error
	Delete(account string) error
}

// platformKeychain is the macOS login Keychain, or nil where there is none.
// Tests replace it with a fake.
var platformKeychain SecretStore = newPlatformKeychain()

func secretAccount(path string) (string, error) {
	return filepath.Abs(path)
}

func warnf(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "airclipboard: warning: "+format+"\n", args...)
}

// keychainBundle stores multiple group secrets in a single Keychain item so
// macOS only maintains one ACL entry per config file path.
type keychainBundle struct {
	Version      int               `json:"v"`
	MasterSecret string            `json:"master_secret"`
	Groups       map[string]string `json:"groups,omitempty"`
}

func encodeKeychainSecret(cfg *Config) (string, error) {
	if len(cfg.Groups) == 0 {
		return cfg.MasterSecret, nil
	}
	if len(cfg.Groups) == 1 && (cfg.Groups[0].MasterSecret == "" || cfg.Groups[0].MasterSecret == cfg.MasterSecret) {
		return cfg.MasterSecret, nil
	}
	groups := make(map[string]string, len(cfg.Groups))
	for _, g := range cfg.Groups {
		if g.ID != "" && g.MasterSecret != "" {
			groups[g.ID] = g.MasterSecret
		}
	}
	raw, err := json.Marshal(keychainBundle{
		Version:      1,
		MasterSecret: cfg.MasterSecret,
		Groups:       groups,
	})
	if err != nil {
		return "", err
	}
	return string(raw), nil
}

func stripOnDiskSecrets(cfg *Config) *Config {
	onDisk := *cfg
	onDisk.MasterSecret = ""
	if len(cfg.Groups) > 0 {
		groups := make([]Group, len(cfg.Groups))
		copy(groups, cfg.Groups)
		for i := range groups {
			groups[i].MasterSecret = ""
		}
		onDisk.Groups = groups
	}
	return &onDisk
}

// storeSecret writes cfg's Master Secret(s) to the Keychain when possible, sets
// cfg.SecretStore, and returns the copy of cfg to write to disk.
func storeSecret(path string, cfg *Config, keychain SecretStore) (*Config, error) {
	account, err := secretAccount(path)
	if err != nil {
		return nil, err
	}
	if keychain != nil {
		if os.Getenv(SecretStoreEnv) == SecretStoreFile {
			warnf("%s=file is set; storing the Master Secret in %s", SecretStoreEnv, path)
		} else {
			encoded, encErr := encodeKeychainSecret(cfg)
			if encErr != nil {
				return nil, encErr
			}
			if err := keychain.Set(account, encoded); err != nil {
				warnf("Keychain write failed (%v); storing the Master Secret in %s", err, path)
			} else {
				cfg.SecretStore = SecretStoreKeychain
				return stripOnDiskSecrets(cfg), nil
			}
		}
		// Don't leave an old secret behind when this path moves to the file.
		if previousStore(path) == SecretStoreKeychain {
			if err := keychain.Delete(account); err != nil && !errors.Is(err, ErrSecretNotFound) {
				warnf("could not delete the old Keychain item: %v", err)
			}
		}
	}
	cfg.SecretStore = SecretStoreFile
	onDisk := *cfg
	return &onDisk, nil
}

// previousStore returns the secret_store of the config currently at path, or "".
func previousStore(path string) string {
	raw, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	var c struct {
		SecretStore string `json:"secret_store"`
	}
	if json.Unmarshal(raw, &c) != nil {
		return ""
	}
	return c.SecretStore
}

// resolveSecret fills cfg's Master Secret(s) from the store named by cfg.SecretStore.
func resolveSecret(path string, cfg *Config, keychain SecretStore) error {
	switch cfg.SecretStore {
	case "", SecretStoreFile:
		return nil
	case SecretStoreKeychain:
	default:
		return fmt.Errorf("unknown secret_store %q in %s", cfg.SecretStore, path)
	}
	if keychain == nil {
		return fmt.Errorf("%s stores the Master Secret in the Keychain, which is not available on this OS", path)
	}
	account, err := secretAccount(path)
	if err != nil {
		return err
	}
	secret, err := keychain.Get(account)
	if errors.Is(err, ErrSecretNotFound) {
		return fmt.Errorf("Master Secret for %s not found in the Keychain (service %s); run `airclipboard init` or `airclipboard pair` again", account, KeychainService)
	}
	if err != nil {
		return fmt.Errorf("read Master Secret from the Keychain: %w (if the login keychain is locked, e.g. over SSH, run `security unlock-keychain`)", err)
	}
	if strings.HasPrefix(secret, "{") {
		var bundle keychainBundle
		if err := json.Unmarshal([]byte(secret), &bundle); err != nil {
			return fmt.Errorf("decode Master Secret bundle from Keychain: %w", err)
		}
		cfg.MasterSecret = bundle.MasterSecret
		for i := range cfg.Groups {
			if s, ok := bundle.Groups[cfg.Groups[i].ID]; ok && s != "" {
				cfg.Groups[i].MasterSecret = s
			}
		}
		return nil
	}
	cfg.MasterSecret = secret
	if len(cfg.Groups) > 0 {
		idx := 0
		for i := range cfg.Groups {
			if cfg.Groups[i].ID == cfg.ActiveGroupID {
				idx = i
				break
			}
		}
		cfg.Groups[idx].MasterSecret = secret
	}
	return nil
}
