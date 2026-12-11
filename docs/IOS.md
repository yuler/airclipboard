# iOS Client v1 Decisions

Decisions for the first iOS client, extending [ARCHITECTURE.md §6](./ARCHITECTURE.md#6-ultra-short-mobile-trigger-paths). Terms follow [`GLOSSARY.md`](../GLOSSARY.md).

- **Platform & distribution**: Minimum iOS 18. v1 installs from Xcode onto personal devices; TestFlight follows once stable. App Store release is tracked separately.
- **Project layout**: `ios/` generated with XcodeGen (matching `macos/`). A local Swift Package `AirClipKit` owns CryptoKit encryption, the Wire Envelope, and tier routing, and runs `spec/crypto-test-vectors.json` via `swift test` in CI. Targets: host app (also hosts the AppIntents), Share Extension, Control Center widget.
- **Pairing**: The phone only joins an existing Channel; it never generates a Master Secret. Entry points are the in-app QR scanner, pasting a Pairing URI, and the registered `airclip://` URL scheme (system Camera). Every path lands on a confirmation screen showing the Relay URL before saving. The user names the device at pairing (prefilled with the model name, editable later), because `UIDevice.name` returns only "iPhone".
- **Secret storage**: Master Secret, relay token, and `sender_id` live in the Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` in a shared App Group access group, never synced to iCloud Keychain.
- **Leave**: Settings offers Leave (delete the local Master Secret and return to unpaired). The phone offers no Re-key; a lost phone is handled by Re-keying from a desktop and pairing the remaining devices again.
- **Direct Endpoint discovery**: Candidates are the Pairing URI `d=` hints plus addresses cached from an mDNS `_airclip._tcp` browse each time the host app comes to the foreground. Triggers only probe cached candidates (150 ms cap each); they never browse.
- **Pull**: Queries every cached Direct Endpoint (`GET /latest`) and the Relay in parallel within a ~1 s budget, decrypts all responses, and keeps the payload with the newest `ts`. Old payloads are still written; the dialog states the sender and age (e.g. "Pulled · from Mac · 2 min ago") and the text is returned as the intent output. With nothing available the clipboard is left untouched.
- **Push feedback**: The dialog names the route ("Pushed · LAN 14ms", or "Pushed · Relay" when only the Relay succeeded). Failures state the reason. Control Center buttons cannot show dialogs: haptic on success, local notification on failure.
- **Share Extension**: Takes the first plain-text or URL item (URL sent as its absolute string), rejects images and files, shows no compose UI, Pushes immediately and dismisses with a checkmark. It never writes the phone's own clipboard.
- **Scope**: Content over 64 KiB or non-text is rejected with a hint, never truncated. Phones cannot create Guest Channels in v1.
