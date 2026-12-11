//go:build !darwin

package config

// Only macOS has a Keychain; elsewhere the Master Secret stays in the file.
func newPlatformKeychain() SecretStore { return nil }
