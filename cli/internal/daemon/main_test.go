package daemon

import (
	"os"
	"testing"
)

// TestMain keeps tests that save configs off the real macOS Keychain.
func TestMain(m *testing.M) {
	os.Setenv("AIRCLIP_SECRET_STORE", "file")
	os.Exit(m.Run())
}
