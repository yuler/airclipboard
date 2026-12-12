---
status: accepted
---

# Master Secret in the macOS Login Keychain

On macOS the Headless Daemon stores the Master Secret as a generic-password item in the login (file-based) Keychain, written through Security.framework via cgo, with service `dev.yuler.airclipboard` and the absolute config file path as the account. `config.json` then omits `master_secret` and records `"secret_store": "keychain"`. Linux and other OSes keep the secret in the 0600 `config.json` with `"secret_store": "file"`; a config with no `secret_store` is read as `file`, so older configs keep working without migration.

## Considered Options

- **Shell out to `/usr/bin/security`**: No cgo, but the item's ACL would trust the `security` tool, so any process could read the secret by running it.
- **Data-protection keychain (`kSecUseDataProtectionKeychain`)**: Needs a provisioning profile, which a CLI or Homebrew binary does not have.
- **File only**: Simplest, but any process running as the user (or a backup) can read the secret.

## Consequences

- The Keychain ACL trusts the binary that created the item, so a stable Developer ID signature (#13) is needed for updates to read it without a prompt.
- Fallback to the file happens only at write time (init, pair, reset): `AIRCLIPBOARD_SECRET_STORE=file` or a failed Keychain write stores the secret in the file and logs a warning. At read time a locked or unreadable Keychain is an error that suggests `security unlock-keychain`, never a silent fallback.
- Tests use a fake store; the real Keychain test runs only with `AIRCLIPBOARD_KEYCHAIN_TEST=1`.
