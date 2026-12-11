package config

import (
	"path/filepath"
	"testing"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

func TestPairingURIRoundTrip(t *testing.T) {
	secret, err := crypto.GenerateMasterSecret()
	if err != nil {
		t.Fatal(err)
	}
	orig := &Config{
		MasterSecret:    secret,
		RelayURL:        "https://relay.example.com",
		RelayToken:      "tok-123",
		DirectEndpoints: []string{"http://192.168.1.10:47890", "http://100.64.0.5:47890"},
		DeviceName:      "MacBook",
		SenderID:        "dev-1",
	}
	uri := orig.PairingURI()
	parsed, err := ParsePairingURI(uri)
	if err != nil {
		t.Fatalf("ParsePairingURI failed: %v", err)
	}
	if parsed.MasterSecret != orig.MasterSecret {
		t.Fatalf("secret mismatch")
	}
	if parsed.RelayURL != orig.RelayURL {
		t.Fatalf("relay mismatch: %s", parsed.RelayURL)
	}
	if parsed.RelayToken != orig.RelayToken {
		t.Fatalf("token mismatch: %s", parsed.RelayToken)
	}
	if len(parsed.DirectEndpoints) != 2 {
		t.Fatalf("expected 2 direct endpoints, got %d", len(parsed.DirectEndpoints))
	}
}

func TestSaveAndLoadConfig(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "config.json")
	secret, _ := crypto.GenerateMasterSecret()
	orig := &Config{
		MasterSecret: secret,
		RelayURL:     "http://127.0.0.1:8080",
		DeviceName:   "TestPC",
		SenderID:     "sender-1",
		ListenAddr:   ":47890",
	}
	if err := Save(path, orig); err != nil {
		t.Fatal(err)
	}
	loaded, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if loaded.MasterSecret != orig.MasterSecret || loaded.RelayURL != orig.RelayURL {
		t.Fatalf("loaded config mismatch: %+v", loaded)
	}
}
