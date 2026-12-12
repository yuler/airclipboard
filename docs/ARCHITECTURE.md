# airclipboard Tech Stack & Architecture

> Scope: Personal cross-device plain-text cloud clipboard. Logically peer-to-peer, zero-account anonymous pairing, end-to-end encrypted (E2EE), ultra-short mobile trigger paths, supporting LAN / Tailscale direct delivery and a self-hostable blind relay.

---

## 1. Core Architectural Principles

1. **Strict scope restraint**: Sync short plain-text payloads only (recommended per-item cap: 32KB–64KB). No file transfers, rich text sync, cloud history archive, or permanent public short links.
2. **Blind relay + zero-knowledge E2EE**: The relay server only forwards and briefly caches ciphertext. No user accounts; plaintext and encryption keys never touch the server.
3. **Logical peering + three-tier routing**: Avoid a fixed C/S single point of dependency. All devices are logically peers; senders automatically probe and fall back across `LAN direct → Tailscale direct → Relay`.
4. **Decoupled daemon and UI**: Across all desktop platforms (macOS, Linux, Windows), core sync lives in a single Go **Headless Daemon** (`airclipboard`) while each desktop environment attaches the lightest native UI shell over a local Unix Domain Socket (HTTP JSON + SSE).

---

## 2. Per-Platform Tech Stack & Trade-offs

| Module / Platform                | Selected Stack (v1 Mainline)                                                                                                                                      | Core Responsibilities & Rationale                                                                                                               | Alternatives & Trade-offs                                                                                                                                    |
| -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Relay server**                 | **Rust** (`axum` + `tokio` + `dashmap` + `rust-embed`)                                                                                                            | High performance, minimal memory footprint, low churn; compiles to a single static binary (with embedded static web) ideal for self-hosting. Enforces 96KB cap, per-IP rate limits, LRU channel cap, 5-min TTL, and optional `AIRCLIPBOARD_RELAY_TOKEN`. | **Cloudflare Workers (TypeScript + Durable Objects / KV)**: One-click free hosted option sharing the exact same minimal HTTP/WS protocol.                    |
| **CLI / Desktop daemon / TUI**   | **Go** (`airclipboard`: `cobra` + `bubbletea` + GoReleaser)                                                                                                            | Fast builds, effortless cross-compilation and multi-platform releases; one codebase covers CLI, unified Headless Daemon (bundled in macOS `.app` and Linux/Windows), QR, mDNS, and TUI. | **Rust CLI**: Could share a protocol crate with Relay, but slower build/TUI iteration than Go; not chosen for v1.                                            |
| **macOS desktop**                | **Swift** (SwiftUI `MenuBarExtra` thin shell + bundled `airclipboard` daemon)                                                                                          | Ultra-light native menu bar UI communicating with the bundled Go Headless Daemon over Unix Socket (HTTP JSON + SSE); avoids duplicating WS/mDNS/echo-loop logic. | Pure Swift sync engine sharing a Swift Package with iOS (duplicates stateful desktop daemon logic).                                                          |
| **iOS mobile**                   | **Swift** (`AppIntents` + `Share Extension`)                                                                                                                      | Deep integration with Shortcuts, Control Center, Action Button, Back Tap, and Share Sheet, working around iOS background clipboard limits.      | **v2 enhancement**: `Custom Keyboard Extension` (one-tap Pull directly into any text field).                                                                 |
| **Android mobile**               | **Kotlin** (`TileService` + transparent Activity + `ACTION_PROCESS_TEXT`)                                                                                         | Quick Settings tile for instant push-and-exit, plus text-selection menu trigger with zero screen-switching friction.                            | Accessibility Service / Shizuku background watcher (battery-heavy and permission-sensitive; not the default).                                                |
| **Linux desktop UI**             | **Go Headless Daemon + thin per-DE shell**<br>• Omarchy/Hyprland: Waybar module + Go TUI<br>• Ubuntu/GNOME: SNI tray + tiny GNOME Shell extension<br>• KDE/other: pure Go D-Bus SNI tray + local Web UI | Respects clipboard permission differences across Wayland compositors with zero heavy runtime dependencies.                                      | • **Tauri v2**: Reuses static web across Linux/Windows, but depends on WebKitGTK.<br>• **Qt 6 (QML)**: Heavy C++ packaging and still cannot bypass GNOME Wayland limits.<br>• **GTK4 / Libadwaita**: Native only on GNOME. |
| **Windows desktop**              | **TBD** (MVP covered by **Go CLI + Go tray + local Web UI**)                                                                                                      | Infrequently used; zero extra upfront cost by reusing the Go stack for full sync.                                                               | If a richer GUI is needed later, prefer **Tauri v2** or **Qt 6**.                                                                                            |
| **Web (guest / emergency)**      | **Pure static HTML + CSS3 + TypeScript** (native Web Crypto API)                                                                                                  | Zero heavy dependencies, tiny bundle embedded directly into the Rust Relay binary for app-free temporary QR sharing and emergency send/receive. | **React + Vite**: Switch only if web interactions grow substantially more complex (e.g., multi-item staging panel).                                          |

---

## 3. System Architecture & Three-Tier Routing

Every desktop client runs a lightweight local listener sharing the same minimal HTTP interface as the Relay. Mobile clients maintain an ordered list of node endpoints and automatically pick the fastest reachable path:

```mermaid
flowchart TB
    subgraph Mobile["Mobile (Stateless HTTP/HTTPS Requests)"]
        iOS["iOS (Swift)<br/>Shortcuts / AppIntent / Share Ext"]
        Android["Android (Kotlin)<br/>Quick Tile / Text Selection / Share"]
    end

    subgraph Guest["Temporary Guest"]
        Web["Static Web (HTML + TS)<br/>In-browser Web Crypto E2EE"]
    end

    subgraph Routing["Three-Tier Auto-Routing (Priority Probe)"]
        L1["Level 1: LAN Direct (HTTP + E2EE)<br/>mDNS _airclipboard._tcp local push (<150ms)"]
        L2["Level 2: Tailscale Direct (HTTP + E2EE)<br/>WireGuard tunnel / MagicDNS"]
        L3["Level 3: Rust Relay / CF Worker (HTTPS/WSS)<br/>Public blind relay + short-TTL memory cache"]
    end

    subgraph Desktop["Desktop (Unified Go Daemon + Thin UI Shell)"]
        Mac["macOS (SwiftUI MenuBarExtra + airclipboard daemon)"]
        Linux["Linux (airclipboard daemon + Omarchy Waybar/TUI)"]
        Win["Windows (airclipboard CLI / Tray)"]
    end

    Mobile --> L1
    Mobile --> L2
    Mobile --> L3
    Guest --> L3

    L1 --> Desktop
    L2 --> Desktop
    L3 <-->|"Persistent WebSocket"| Desktop
```

### Asymmetric Transport Design (Battery & Reliability)

- **Desktop (PC)**: Runs the unified Go **Headless Daemon** (`airclipboard daemon`), maintaining a lightweight **persistent WebSocket (`WSS`)** to the Relay while listening on a local **HTTP** port (advertised via mDNS `_airclipboard._tcp`) for LAN / Tailscale direct pushes. Auto-watches the system clipboard by default (with quick pause toggle, 64KB UTF-8 cap, and macOS `ConcealedType`/`TransientType`/`AutoGeneratedType` filtering). Exposes a local Unix Domain Socket (`~/.local/state/airclipboard/daemon.sock`, HTTP JSON + SSE) for thin desktop UI shells and CLI commands.
- **Mobile (Phone)**: **No background WebSocket**. Both Push and Pull use **stateless HTTP (Direct) / HTTPS (Relay) `POST` / `GET`**, completing and disconnecting within the ~1-second lifecycle of a Shortcut or transparent Activity. In multi-desktop setups, reachable Direct Endpoints are pushed in parallel and the Relay also receives the ciphertext (deduplicated via message `id`) so sleeping or off-LAN PCs catch up.
- **Relay cache & quota policy**: Each `channel_id` holds only the **single latest ciphertext** in memory with a default **5-minute TTL** (plus optional burn-after-read). Enforces a hard **96KB** body limit, per-IP rate limiting, bounded LRU channel slots, and an optional `AIRCLIPBOARD_RELAY_TOKEN` for private self-hosting. Sleeping PCs pull the latest item automatically upon reconnecting.

---

## 4. Core Sequence Diagrams

### 4.1 Daily Sync (Mobile One-Tap Push → PC Auto-Clipboard Write)

```mermaid
sequenceDiagram
    autonumber
    participant User as User (Phone)
    participant App as Mobile (iOS/Android)
    participant LAN as LAN / Tailscale
    participant Relay as Rust Relay (Blind Relay)
    participant PC as Desktop (macOS / Linux Daemon)

    Note over PC,Relay: PC holds a persistent WebSocket subscribed to its channel_id

    User->>App: Copy text -> trigger shortcut (Back Tap / Tile / Selection)
    App->>App: Read text and encrypt locally with AES-256-GCM<br/>producing (nonce + ciphertext + tag)

    App->>LAN: Probe direct endpoints first (150ms timeout)
    alt LAN or Tailscale reachable
        LAN->>PC: HTTP POST /push (encrypted envelope)
        PC-->>App: 200 OK
    else Off-network or target PC asleep
        App->>Relay: HTTPS POST /v1/channels/{channel_id} (encrypted envelope)
        Relay->>Relay: Overwrite in-memory slot (5min TTL)
        Relay-->>App: 200 OK
        Relay-->>PC: WSS Push envelope (or pull on wake/reconnect)
    end

    App-->>User: Haptic / toast "Sent" and exit foreground immediately
    PC->>PC: Decrypt with local AES key
    PC->>PC: Write to system clipboard (mark source to prevent echo loop)
```

### 4.2 Temporary Guest Delegation (No App Install + Zero Master Secret Exposure)

```mermaid
sequenceDiagram
    autonumber
    participant Owner as Owner (Desktop)
    participant Relay as Rust Relay (Embedded Static Web)
    participant Guest as Guest Mobile Browser

    Owner->>Owner: Generate ephemeral pair (guest_channel, guest_key)<br/>with permission (write-only / read-once) and TTL (e.g., 10min)
    Owner->>Relay: Register temporary channel policy & subscribe over WS
    Owner->>Owner: Show QR code:<br/>https://relay/guest#c={guest_channel}&k={guest_key}&m=w

    Note over Guest,Relay: Everything after #fragment in the URL is never sent to the server

    Guest->>Relay: Scan QR and load pure static HTML/TS page
    Relay-->>Guest: Serve static frontend assets
    Guest->>Guest: Paste text; JS reads guest_key from #fragment<br/>and encrypts locally via Web Crypto API
    Guest->>Relay: HTTPS POST /v1/channels/{guest_channel} (ciphertext)
    Relay->>Relay: Verify channel policy (write-only) and expiration
    Relay-->>Owner: WS Push ciphertext
    Owner->>Owner: Decrypt with guest_key and write to clipboard

    Note over Relay: Server destroys the guest channel after 10min or read-once consumption
```

---

## 5. End-to-End Encryption (E2EE) & Cross-Language Consistency

### 5.1 Zero-Account Pairing & Key Derivation

- **Initial pairing**: Any device generates a local 256-bit random `Master Secret` and packs it with endpoint hints (Relay URL, optional Tailscale/LAN address) into a `Pairing URI` (`airclipboard://pair?...`) rendered as a QR code. Another device scans it to pair.
- **At rest (CLI / Headless Daemon)**: on macOS the `Master Secret` is a generic-password item in the login Keychain (service `dev.yuler.airclipboard`, account = config file path) and `config.json` records `"secret_store": "keychain"`. Linux, `AIRCLIPBOARD_SECRET_STORE=file`, or a failed Keychain write keeps it in the 0600 `config.json` with `"secret_store": "file"`. See [ADR 0007](./adr/0007-master-secret-in-macos-keychain.md).
- **Key derivation (HKDF-SHA256)**:
  - `channel_id = HKDF(Master Secret, info="airclipboard-channel-v1")` → sent to the Relay for routing and subscription.
  - `enc_key = HKDF(Master Secret, info="airclipboard-aes256gcm-v1")` → never leaves local devices.
- **Wire envelope & payload encryption**:
  - Outer envelope carries `v` (protocol version), `id` (unique message ID for cross-tier deduplication), `sender_id` (random per-device ID for echo-loop prevention), `nonce` (random 96-bit per message), and `ciphertext`.
  - **AES-256-GCM** encrypts a compact JSON plaintext `{"text": "...", "sender": "iPhone 16", "ts": 1700000000}` so receiver UIs can show the sender device name without exposing it to the Blind Relay. `channel_id` and protocol version are bound as AAD (Additional Authenticated Data) to prevent tampering and cross-channel replay.

### 5.2 Cross-Language Test Vectors (Mandatory)

Because encryption is implemented independently in **Go, Swift, Kotlin, and TypeScript**, the repo maintains `spec/crypto-test-vectors.json` (fixed `master_secret`, `nonce`, `plaintext`, and expected `channel_id`, `ciphertext`, `tag`). Every client's CI must pass these vector tests.

---

## 6. Ultra-Short Mobile Trigger Paths

### iOS (Swift)

1. **Primary (zero app-switch)**: Background `AppIntent` (`PushTextIntent` / `PullTextIntent`) exposed through `AppShortcutsProvider` and `ControlWidget`, bound directly to **Control Center / Action Button / Back Tap / AssistiveTouch**. `PushTextIntent` reads `UIPasteboard` itself; onboarding guides the user once to *Settings → AirClipboard → Paste from Other Apps → Allow* so no paste prompt appears. An optional `text` parameter lets user-built Shortcuts pass content in.
2. **Copy-free send**: Unobtrusive `Share Extension` to encrypt and send selected text or links directly from the Share Sheet, bypassing the `UIPasteboard` paste-permission prompt.
3. **v2 enhancement**: `Custom Keyboard Extension` to pull the desktop clipboard directly into any text field with one tap.

iOS v1 decisions (pairing, storage, Pull/Push behavior, project layout) live in [`docs/IOS.md`](./IOS.md).

### Android (Kotlin)

1. **Primary (transparent trampoline)**: `TileService` Quick Settings tile → launches an animation-free transparent `GhostPushActivity` → reads `ClipboardManager` on `onWindowFocusChanged(true)` → dispatches encryption + send on a background coroutine and calls `finish()` immediately.
2. **Copy-free send**: Register an `ACTION_PROCESS_TEXT` Intent Filter so any text-selection toolbar offers "Send to PC" directly without touching the clipboard.
3. **Share fallback**: Register `ACTION_SEND` for plain text and URLs shared from other apps.

---

## 7. Linux Desktop & Wayland Compatibility

| Environment                         | Clipboard Watch & Write Mechanism                                                                                                                  | UI Surface                                                                                         |
| ----------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| **Hyprland / Sway (incl. Omarchy)** | Go Daemon speaks `ext-data-control-v1` / `wlr-data-control` directly (or wraps `wl-paste --watch`) for seamless background sync.                   | Waybar custom JSON status module + keybinding to launch floating terminal with `airclipboard tui`. |
| **Ubuntu (GNOME Wayland)**          | Because Mutter does not expose data-control protocols, a tiny GNOME Shell extension observes `Meta.Selection` and bridges to the Go Daemon socket; falls back to a shortcut running `airclipboard push` without the extension. | Top-bar GNOME extension menu or system AppIndicator (SNI tray).                                    |
| **KDE / X11 / other DEs**           | KDE uses `ext-data-control-v1`; X11 uses `XFixes`.                                                                                                 | Pure Go D-Bus `StatusNotifierItem` (SNI) tray + click to open local hosted Web UI.                 |

---

## 8. Phased Roadmap

- **Phase 1 (Core loop & UI alignment)**: Build multi-platform UI layout board (`prototypes/`) → lock `spec/` (wire protocol + `spec/crypto-test-vectors.json`) → build **Rust Blind Relay** (`relay/`, with embedded static guest web) + **Go `airclipboard` CLI / Headless Daemon** (`cli/`), verifying LAN / Tailscale / Relay routing and the guest web flow.
- **Phase 2 (Desktop daily drivers)**: Build **macOS SwiftUI `MenuBarExtra` shell** (`macos/`, bundling `airclipboard`) and **Linux Omarchy integration** (Waybar status module + `airclipboard tui` shortcut).
- **Phase 3 (Mobile & release)**: Build **iOS Swift** (`AppIntent` + `Share Extension`), **Android Kotlin** (`TileService` + `ACTION_PROCESS_TEXT` + Share), **Cloudflare Worker** one-click deploy, GoReleaser automation, and self-hosting docs.
