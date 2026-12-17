# airclipboard

[![Release](https://img.shields.io/github/v/release/yuler/airclipboard?label=release)](https://github.com/yuler/airclipboard/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](#license)
[![Website](https://img.shields.io/badge/website-airclipboard.yuler.dev-0f172a)](https://airclipboard.yuler.dev)
[![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20Linux%20%7C%20iOS-informational)](#platforms--architecture)

**English** | [简体中文](./README.zh.md)

**A private plain-text AirDrop — a minimal, zero-account, end-to-end encrypted cross-device clipboard.**

Copy text, a verification code, or a command on your phone and paste it immediately on your computer; copy on your computer and Pull it on your phone with one tap. No OS ecosystem lock-in, no chat-app workarounds, and zero accounts or plaintext collected.

---

## Why airclipboard?

If any of these sound familiar, you know how fragmented existing workarounds are:

* **Mixed ecosystems**: Using iPhone + Linux/Windows, or Android + Mac, where built-in Universal Clipboard / Handoff is unavailable.
* **Restricted networks**: Work machines where signing into personal chat apps isn't an option, or devices sitting on isolated LANs/subnets.
* **Chat apps make terrible clipboards**: Sending a link or OTP through "Saved Messages" / File Transfer, switching apps, selecting, and copying again adds way too much friction.
* **Privacy & zero-account simplicity**: Clipboards carry passwords, tokens, addresses, and sensitive snippets — you shouldn't have to create an account or hand plaintext to someone else's database.
* **Temporary sharing with others / public machines**: Letting a colleague push a config snippet to your clipboard, or pasting once on another machine, without making them install an app or exposing your main Channel.

`airclipboard` does one thing well: **minimize the friction of cross-device plain-text transfer while keeping 100% of privacy control in your hands.**

---

## Core Features

* **Deliberately minimal scope**: Focused on short plain-text Clipboard Payloads (links, code snippets, OTPs, short notes) — no file transfers, rich-text history vaults, or social bloat.
* **Zero-account pairing + End-to-End Encryption (E2EE)**: No signup or login — scan a Pairing URI QR code to share a **Master Secret**. All payloads are encrypted client-side with `AES-256-GCM`; the **Blind Relay** only sees ciphertext and holds only the latest entry briefly in memory.
* **Fast mobile triggers**: Built around native OS triggers to respect iOS/Android background clipboard restrictions:
  * **iOS**: AppIntents / Shortcuts (Back Tap, Action Button, Control Center controls) + Share Extension.
  * **Android** *(planned)*: Quick Settings Tile + `ACTION_PROCESS_TEXT` text-selection menu.
* **Three-tier routing, self-host anywhere**:
  * **LAN Direct Endpoint** (with mDNS discovery) first — works even without internet access.
  * **Tailscale** Direct Endpoint support — private cross-network sync with no public server required.
  * **Self-hosted single-binary Rust Blind Relay** or *(planned)* **Cloudflare Worker**, plus optional fallback to a public Blind Relay.
* **Guest Channel with scoped permissions**: Generate a time-limited QR code from desktop with **write-only** or **read-once** permissions. Guests open a static web page with no app install required; the encryption key stays in the URL `#fragment` (never sent to the relay), and the Guest Channel ends automatically on **Expire**, **Burn**, or owner **Close**.

---

## Platforms & Architecture

| Platform / Component      | Form Factor                                                             | Tech Stack        | Status                     |
| ------------------------- | ----------------------------------------------------------------------- | ----------------- | -------------------------- |
| **Blind Relay**           | Single-binary service (with embedded guest web) / CF Worker *(planned)* | Rust / TypeScript | Implemented (Rust)         |
| **CLI & Headless Daemon** | CLI + background Headless Daemon (Linux TUI / tray planned)             | Go                | Implemented (CLI & Daemon) |
| **macOS**                 | Native menu bar UI Shell + LaunchAgent                                  | Swift             | Implemented                |
| **iOS**                   | AppIntents + Control Center + Share Extension                           | Swift             | Implemented (TestFlight)   |
| **Web (Guest)**           | Zero-install static page (local Web Crypto E2EE)                        | HTML + CSS + JS   | Implemented                |
| **Android**               | Quick Settings Tile + transparent sender + text-selection action        | Kotlin            | Planned                    |
| **Windows**               | CLI / system tray (native GUI TBD)                                      | Go                | Planned                    |

See [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md) for architecture and sequence diagrams, [`spec/PROTOCOL.md`](./spec/PROTOCOL.md) for the protocol specification, and [`GLOSSARY.md`](./GLOSSARY.md) for domain terminology.

---

## Installation

```sh
curl -fsSL https://airclipboard.yuler.dev/install.sh | sh
```

* **macOS 14+**: Installs `AirClipboard.app` to `/Applications` and symlinks the bundled `airclipboard` binary to `~/.local/bin/airclipboard`. Pass `--cli` (`curl -fsSL https://airclipboard.yuler.dev/install.sh | sh -s -- --cli` or `AIRCLIPBOARD_CLI_ONLY=1`) to install only the standalone CLI.
* **Linux (`amd64` / `arm64`)**: Installs the standalone `airclipboard` CLI to `~/.local/bin/airclipboard`.
* Re-run the command to upgrade in place, or set `AIRCLIPBOARD_VERSION=X.Y.Z` to pin a version on the selected release line (`desktop-v*` or `cli-v*`). All artifacts are published on [Releases](https://github.com/yuler/airclipboard/releases).

## Releases

Each release line is tagged and versioned independently (see [`docs/RELEASING.md`](./docs/RELEASING.md) for the full release workflow and versioning guide, or run `mise run release`):

| Release Line | Tag              | Artifacts                                                                           |
| ------------ | ---------------- | ----------------------------------------------------------------------------------- |
| `desktop`    | `desktop-vX.Y.Z` | Signed & notarized DMG (with bundled CLI), `SHA256SUMS`, `appcast.xml`              |
| `cli`        | `cli-vX.Y.Z`     | Standalone CLI (`linux-{amd64,arm64}`, signed `darwin-{amd64,arm64}`), `SHA256SUMS` |
| `relay`      | `relay-vX.Y.Z`   | Planned                                                                             |
| `ios`        | `ios-vX.Y.Z`     | TestFlight upload + GitHub Release notes                                            |
| `android`    | `android-vX.Y.Z` | APK *(planned)*                                                                     |

* **Desktop release**: Pushing a `desktop-vX.Y.Z` tag on `main` triggers `.github/workflows/release-desktop.yml` to build, Developer ID sign, and notarize the DMG (bundling `cli/` from the same commit), publish a GitHub Release (`--latest`), and deploy Pages.
* **CLI release**: Pushing a `cli-vX.Y.Z` tag on `main` triggers `.github/workflows/release-cli.yml` to build standalone Linux and Developer ID signed macOS CLI binaries, publish a GitHub Release, and deploy Pages.
* **iOS release**: Pushing an `ios-vX.Y.Z` tag on `main` triggers `.github/workflows/release-ios.yml` to archive, sign, and upload to TestFlight (with `MARKETING_VERSION=X.Y.Z`), publish a GitHub Release, and deploy Pages.
* **`latest.json`**: During Pages deployment, [`scripts/pages-latest-json.sh`](./scripts/pages-latest-json.sh) generates `https://airclipboard.yuler.dev/releases/<line>/latest.json` from GitHub Releases for `install.sh` and update checks. Re-run the Pages workflow after editing a Release manually.
* **Auto-update**: The macOS app uses [Sparkle](https://sparkle-project.org). [`scripts/macos-appcast.sh`](./scripts/macos-appcast.sh) builds `appcast.xml` plus binary deltas from the previous 3 desktop releases and attaches them to the Release; Pages serves the feed at `https://airclipboard.yuler.dev/releases/desktop/appcast.xml`. The update dialog lists the changes of every version in between. One-time setup: run Sparkle's `generate_keys`, store the private key as the `SPARKLE_EDDSA_PRIVATE_KEY` secret and the public key as the `SPARKLE_PUBLIC_ED_KEY` repository variable. `airclipboard upgrade` updates in place automatically (`desktop` line when run from inside `AirClipboard.app`, `cli` line for standalone Linux/macOS installs; `--check` only lists the changes link).
* **Local builds**: Run `VERSION=X.Y.Z mise run macos:release` (output in `macos/.build/release/`) or `VERSION=X.Y.Z mise run cli:release` (output in `cli/.build/release/`). Signing credentials are read from root `.env` (see [`.env.example`](./.env.example)); without credentials, macOS signing falls back to ad-hoc and skips notarization.

---

## Connection & Deployment Modes

`airclipboard` supports three transport/deployment modes that can be combined with automatic fallback:

1. **LAN / Tailscale Direct Endpoint (zero server)**: The desktop Headless Daemon advertises a Direct Endpoint (over mDNS on LAN or via Tailscale) so mobile devices Push and Pull directly without touching the public internet.
2. **Self-hosted Rust Blind Relay (recommended for self-hosting)**: A single low-memory binary with the guest web page embedded — drop it on any VPS or home NAS.
3. **Cloudflare Worker *(planned)***: One-click deployment to your own Cloudflare account for zero-cost cross-network sync.

---

## Roadmap

- [x] Minimal HTTP/WS protocol spec (`spec/PROTOCOL.md`) and cross-language E2EE test vectors (`spec/crypto-test-vectors.json`)
- [x] Rust Blind Relay (in-memory TTL, rate limiting, and embedded static guest web page)
- [x] Go CLI & Headless Daemon (macOS Keychain Master Secret storage, mDNS Direct Endpoint, Linux clipboard support)
- [x] macOS Swift menu bar UI Shell (signed & notarized DMG release)
- [x] iOS Swift client (`AirClipboardKit`, AppIntents, Control Center controls, Share Extension, TestFlight CI)
- [x] Temporary Guest Channel QR flow (`write-only` / `read-once` + Guest Owner Close)
- [ ] Linux TUI / system tray
- [ ] iOS App Store release
- [ ] Relay prebuilt binaries / Docker image (`relay-v*` release line)
- [ ] Android Kotlin client (`TileService` Quick Settings Tile + `ACTION_PROCESS_TEXT`)
- [ ] Cloudflare Worker one-click deployment template
- [ ] Windows CLI / system tray

---

## License

MIT
