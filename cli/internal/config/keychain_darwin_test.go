//go:build darwin

package config

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
)

// TestRealKeychain talks to the login Keychain, which may prompt, so it only
// runs with AIRCLIPBOARD_KEYCHAIN_TEST=1.
func TestRealKeychain(t *testing.T) {
	if os.Getenv("AIRCLIPBOARD_KEYCHAIN_TEST") != "1" {
		t.Skip("set AIRCLIPBOARD_KEYCHAIN_TEST=1 to use the real Keychain")
	}
	t.Setenv(SecretStoreEnv, "")
	kc := newPlatformKeychain()
	path := filepath.Join(t.TempDir(), "config.json")
	account, _ := filepath.Abs(path)
	t.Cleanup(func() { _ = kc.Delete(account) })

	cfg := testConfig(t)
	if err := save(path, cfg, kc); err != nil {
		t.Fatal(err)
	}
	if cfg.SecretStore != SecretStoreKeychain {
		t.Fatalf("secret_store = %q", cfg.SecretStore)
	}
	loaded, err := load(path, kc)
	if err != nil || loaded.MasterSecret != cfg.MasterSecret {
		t.Fatalf("load: %v", err)
	}

	next := testConfig(t) // overwrite, as Reset does
	if err := save(path, next, kc); err != nil {
		t.Fatal(err)
	}
	if got, err := kc.Get(account); err != nil || got != next.MasterSecret {
		t.Fatalf("update: %v", err)
	}

	if err := kc.Delete(account); err != nil {
		t.Fatal(err)
	}
	if _, err := kc.Get(account); !errors.Is(err, ErrSecretNotFound) {
		t.Fatalf("after delete: %v", err)
	}
}
