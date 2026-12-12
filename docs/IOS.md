# iOS Client v1 Decisions

Decisions for the first iOS client, extending [ARCHITECTURE.md §6](./ARCHITECTURE.md#6-ultra-short-mobile-trigger-paths). Terms follow [`GLOSSARY.md`](../GLOSSARY.md).

- **Platform & distribution**: Minimum iOS 18. v1 installs from Xcode onto personal devices; TestFlight follows once stable. App Store release is tracked separately.
- **Project layout**: `ios/` generated with XcodeGen (matching `macos/`). A local Swift Package `AirClipboardKit` owns CryptoKit encryption, the Wire Envelope, and tier routing, and runs `spec/crypto-test-vectors.json` via `swift test` in CI. Targets: host app (also hosts the AppIntents), Share Extension, Control Center widget.
- **Pairing**: The phone only joins an existing Channel; it never generates a Master Secret. Entry points are the in-app QR scanner, pasting a Pairing URI, and the registered `airclipboard://` URL scheme (system Camera). Every path lands on a confirmation screen showing the Relay URL before saving. The user names the device at pairing (prefilled with the model name, editable later), because `UIDevice.name` returns only "iPhone".
- **Secret storage**: Master Secret, relay token, and `sender_id` live in the Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` in a shared App Group access group, never synced to iCloud Keychain.
- **Leave**: Settings offers Leave (delete the local Master Secret and return to unpaired). The phone offers no Re-key; a lost phone is handled by Re-keying from a desktop and pairing the remaining devices again.
- **Direct Endpoint discovery**: Candidates are the Pairing URI `d=` hints plus addresses cached from an mDNS `_airclipboard._tcp` browse each time the host app comes to the foreground. Triggers only probe cached candidates (150 ms cap each); they never browse.
- **Pull**: Queries every cached Direct Endpoint (`GET /latest`) and the Relay in parallel within a ~1 s budget, decrypts all responses, and keeps the payload with the newest `ts`. Old payloads are still written; the dialog states the sender and age (e.g. "Pulled · from Mac · 2 min ago") and the text is returned as the intent output. With nothing available the clipboard is left untouched.
- **Push feedback**: The dialog names the route ("Pushed · LAN 14ms", or "Pushed · Relay" when only the Relay succeeded). Failures state the reason. Control Center buttons cannot show dialogs, and an intent running in the background cannot play haptics: success relies on the control's own tap feedback, and failure (or nothing to Pull) posts a local notification.
- **Share Extension**: Takes the first plain-text or URL item (URL sent as its absolute string), rejects images and files, shows no compose UI, Pushes immediately and dismisses with a checkmark. It never writes the phone's own clipboard.
- **Scope**: Content over 64 KiB or non-text is rejected with a hint, never truncated. Phones cannot create Guest Channels in v1.

## Build & run

| Task                      | What it does                                                                             |
| ------------------------- | ---------------------------------------------------------------------------------------- |
| `mise run ios:test`       | `swift test` in `ios/AirClipboardKit`, including `spec/crypto-test-vectors.json`              |
| `mise run ios:build`      | Unsigned iOS Simulator build of the app and both extensions (what CI runs)               |
| `mise run ios:open`       | Generates `ios/AirClipboard.xcodeproj` and opens Xcode to run on a device                     |
| `mise run ios:testflight` | Archives, signs, and uploads to TestFlight (`DESTINATION=export` only builds the `.ipa`) |

Device builds need a paid team for the App Group (`group.dev.yuler.airclipboard`). Set `APPLE_TEAM_ID` in `.env` (see `.env.example`) or the environment; `scripts/ios-project.sh` passes it to XcodeGen.

## TestFlight

- **Version**: `MARKETING_VERSION` in `ios/project.yml`; bump it by PR when starting the next version. The build number is Beijing time `YYYYMMDDHHMM`, so builds read like `0.0.1 (202612121030)`.
- **When**: `.github/workflows/testflight.yml` uploads on PRs labeled `testflight` (again on every push while labeled) or from the Actions tab (`workflow_dispatch`).
- **Signing**: [`scripts/ios-testflight.sh`](../scripts/ios-testflight.sh) imports the Apple Distribution `.p12` into a temporary keychain, fetches (or creates) the App Store profiles for the app and both extensions with [`asc`](https://github.com/rudrankriyam/App-Store-Connect-CLI), and signs manually. Credentials: `.env.example`.
- **App Store**: submit a build for review in App Store Connect by hand; after approval tag the commit `ios-vX.Y.Z` and publish a GitHub Release as the record.


| Target            | Bundle ID                             | Sources                             |
| ----------------- | ------------------------------------- | ----------------------------------- |
| `AirClipboard`         | `dev.yuler.airclipboard.ios`          | `ios/AirClipboard`, `ios/Shared`         |
| `AirClipboardShare`    | `dev.yuler.airclipboard.ios.share`    | `ios/ShareExtension`                |
| `AirClipboardControls` | `dev.yuler.airclipboard.ios.controls` | `ios/AirClipboardControls`, `ios/Shared` |

`ios/Shared` holds the code every entry point uses (Push/Pull feedback, Control Center intents, the string catalog). The Control Center intents are compiled into both the app and the widget so the system runs them in the app process.

Until desktop daemons advertise `_airclipboard._tcp`, the mDNS browse finds nothing and Direct Endpoints come only from the Pairing URI `d=` hints.
