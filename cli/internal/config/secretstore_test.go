package config

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

// fakeStore is an in-memory SecretStore. getErr/setErr force failures.
type fakeStore struct {
	items  map[string]string
	getErr error
	setErr error
}

func newFakeStore() *fakeStore { return &fakeStore{items: map[string]string{}} }

func (f *fakeStore) Get(account string) (string, error) {
	if f.getErr != nil {
		return "", f.getErr
	}
	s, ok := f.items[account]
	if !ok {
		return "", ErrSecretNotFound
	}
	return s, nil
}

func (f *fakeStore) Set(account, secret string) error {
	if f.setErr != nil {
		return f.setErr
	}
	f.items[account] = secret
	return nil
}

func (f *fakeStore) Delete(account string) error {
	if _, ok := f.items[account]; !ok {
		return ErrSecretNotFound
	}
	delete(f.items, account)
	return nil
}

// TestMain keeps every test in this package off the real Keychain.
func TestMain(m *testing.M) {
	platformKeychain = newFakeStore()
	os.Exit(m.Run())
}

func testConfig(t *testing.T) *Config {
	t.Helper()
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	return &Config{MasterSecret: secret, RelayURL: "http://127.0.0.1:8080", DeviceName: "T", SenderID: "s"}
}

func readRaw(t *testing.T, path string) map[string]any {
	t.Helper()
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatal(err)
	}
	return m
}

func TestSaveUsesKeychain(t *testing.T) {
	t.Setenv(SecretStoreEnv, "")
	store := newFakeStore()
	path := filepath.Join(t.TempDir(), "config.json")
	cfg := testConfig(t)
	if err := save(path, cfg, store); err != nil {
		t.Fatal(err)
	}
	raw := readRaw(t, path)
	if _, ok := raw["master_secret"]; ok {
		t.Fatal("master_secret written to file")
	}
	if raw["secret_store"] != SecretStoreKeychain {
		t.Fatalf("secret_store = %v", raw["secret_store"])
	}
	account, _ := filepath.Abs(path)
	if store.items[account] != cfg.MasterSecret {
		t.Fatal("secret not stored under the absolute config path")
	}
	loaded, err := load(path, store)
	if err != nil {
		t.Fatal(err)
	}
	if loaded.MasterSecret != cfg.MasterSecret {
		t.Fatal("loaded secret mismatch")
	}
}

func TestSaveFallsBackToFile(t *testing.T) {
	cases := map[string]struct {
		env   string
		store *fakeStore
	}{
		"env":         {env: SecretStoreFile, store: newFakeStore()},
		"write fails": {store: &fakeStore{items: map[string]string{}, setErr: errors.New("locked")}},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			t.Setenv(SecretStoreEnv, tc.env)
			path := filepath.Join(t.TempDir(), "config.json")
			cfg := testConfig(t)
			if err := save(path, cfg, tc.store); err != nil {
				t.Fatal(err)
			}
			raw := readRaw(t, path)
			if raw["master_secret"] != cfg.MasterSecret || raw["secret_store"] != SecretStoreFile {
				t.Fatalf("unexpected file contents: %v", raw["secret_store"])
			}
			if len(tc.store.items) != 0 {
				t.Fatal("secret left in the Keychain")
			}
			loaded, err := load(path, tc.store)
			if err != nil || loaded.MasterSecret != cfg.MasterSecret {
				t.Fatalf("load: %v", err)
			}
		})
	}
}

func TestNoKeychainWritesFile(t *testing.T) {
	path := filepath.Join(t.TempDir(), "config.json")
	cfg := testConfig(t)
	if err := save(path, cfg, nil); err != nil {
		t.Fatal(err)
	}
	if raw := readRaw(t, path); raw["master_secret"] != cfg.MasterSecret || raw["secret_store"] != SecretStoreFile {
		t.Fatal("expected the secret in the file")
	}
}

func TestSwitchToFileDeletesKeychainItem(t *testing.T) {
	t.Setenv(SecretStoreEnv, "")
	store := newFakeStore()
	path := filepath.Join(t.TempDir(), "config.json")
	if err := save(path, testConfig(t), store); err != nil {
		t.Fatal(err)
	}
	t.Setenv(SecretStoreEnv, SecretStoreFile)
	if err := save(path, testConfig(t), store); err != nil {
		t.Fatal(err)
	}
	if len(store.items) != 0 {
		t.Fatal("old Keychain item not deleted")
	}
}

func TestLegacyConfigWithoutSecretStore(t *testing.T) {
	path := filepath.Join(t.TempDir(), "config.json")
	cfg := testConfig(t)
	data, _ := json.Marshal(map[string]string{"master_secret": cfg.MasterSecret, "relay_url": cfg.RelayURL})
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatal(err)
	}
	loaded, err := load(path, &fakeStore{getErr: errors.New("must not be called")})
	if err != nil || loaded.MasterSecret != cfg.MasterSecret {
		t.Fatalf("legacy load: %v", err)
	}
}

func TestLoadKeychainErrors(t *testing.T) {
	path := filepath.Join(t.TempDir(), "config.json")
	if err := os.WriteFile(path, []byte(`{"secret_store":"keychain","relay_url":"x"}`), 0o600); err != nil {
		t.Fatal(err)
	}
	cases := map[string]struct {
		store SecretStore
		want  string
	}{
		"locked":      {&fakeStore{getErr: errors.New("interaction not allowed")}, "security unlock-keychain"},
		"missing":     {newFakeStore(), "not found in the Keychain"},
		"unsupported": {nil, "not available on this OS"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			_, err := load(path, tc.store)
			if err == nil || !strings.Contains(err.Error(), tc.want) {
				t.Fatalf("err = %v, want it to mention %q", err, tc.want)
			}
		})
	}
}

func TestSaveStripsGroupSecretsWhenUsingKeychain(t *testing.T) {
	t.Setenv(SecretStoreEnv, "")
	store := newFakeStore()
	path := filepath.Join(t.TempDir(), "config.json")

	s1, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	s2, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}

	cfg := &Config{
		MasterSecret:  s1,
		RelayURL:      "https://relay.example.com",
		DeviceName:    "Mac",
		SenderID:      "sender-1",
		ActiveGroupID: "work",
		Groups: []Group{
			{ID: "default", Name: "Personal", MasterSecret: s1, RelayURL: "https://relay.example.com"},
			{ID: "work", Name: "Work", MasterSecret: s2, RelayURL: "https://relay2.example.com"},
		},
	}
	cfg.EnsureGroups()

	if err := save(path, cfg, store); err != nil {
		t.Fatal(err)
	}

	// Ensure in-memory cfg still retains all secrets.
	if cfg.MasterSecret != s2 || cfg.Groups[0].MasterSecret != s1 || cfg.Groups[1].MasterSecret != s2 {
		t.Fatal("save mutated in-memory secrets")
	}

	// Ensure disk JSON contains zero plaintext secrets.
	diskBytes, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	diskStr := string(diskBytes)
	if strings.Contains(diskStr, s1) || strings.Contains(diskStr, s2) {
		t.Fatalf("plaintext group master_secret leaked to config.json:\n%s", diskStr)
	}

	// Verify file permissions are 0600.
	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if perm := info.Mode().Perm(); perm != 0o600 {
		t.Fatalf("config file mode = %o, want 0600", perm)
	}

	// Round-trip load restores every group's secret from Keychain.
	loaded, err := load(path, store)
	if err != nil {
		t.Fatal(err)
	}
	if loaded.MasterSecret != s2 {
		t.Fatalf("loaded active MasterSecret = %q, want %q", loaded.MasterSecret, s2)
	}
	if len(loaded.Groups) != 2 || loaded.Groups[0].MasterSecret != s1 || loaded.Groups[1].MasterSecret != s2 {
		t.Fatalf("loaded group secrets mismatch: %+v", loaded.Groups)
	}
}

func TestSaveSingleGroupEnsureGroupsStripsDiskSecret(t *testing.T) {
	t.Setenv(SecretStoreEnv, "")
	store := newFakeStore()
	path := filepath.Join(t.TempDir(), "config.json")

	cfg := testConfig(t)
	cfg.EnsureGroups()

	if err := save(path, cfg, store); err != nil {
		t.Fatal(err)
	}

	diskBytes, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(diskBytes), cfg.MasterSecret) {
		t.Fatalf("plaintext master_secret leaked to config.json:\n%s", string(diskBytes))
	}

	loaded, err := load(path, store)
	if err != nil {
		t.Fatal(err)
	}
	if loaded.MasterSecret != cfg.MasterSecret || len(loaded.Groups) != 1 || loaded.Groups[0].MasterSecret != cfg.MasterSecret {
		t.Fatalf("loaded single-group config mismatch: %+v", loaded)
	}
}
