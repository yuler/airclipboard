---
status: accepted
---

# Polyglot Client Stack and Unified Headless Desktop Daemon

Each platform uses the stack that best fits its OS integration and distribution constraints: Rust for the single-binary blind relay (embedding static HTML/TS web assets), Go (`airclipboard`) for the CLI, TUI, and unified **Headless Daemon** bundled across all desktop platforms (macOS, Linux, Windows), native Swift for the thin macOS `MenuBarExtra` UI shell and stateless iOS client (`AppIntents` + `Share Extension`), and native Kotlin for Android. All desktop UI shells (macOS SwiftUI menu bar, Omarchy Waybar/TUI, GNOME extension, D-Bus SNI tray) communicate with the local `airclipboard` daemon over a Unix Domain Socket (HTTP JSON + SSE), keeping WebSocket reconnection, mDNS discovery, echo-loop prevention, and clipboard watching in one codebase.

## Considered Options

- **Native Swift sync engine on macOS (sharing a Swift Package with iOS)**: Avoids bundling a Go binary inside the macOS `.app`, but duplicates stateful WebSocket, mDNS, local HTTP listener, and echo-loop logic across Go and Swift.
- **Rust CLI sharing a crate with Relay**: Eliminates one crypto implementation, but slower compile times and weaker TUI/cross-release ergonomics than Go.
- **Cross-platform GUI wrapper (Tauri v2 / Electron / Qt 6)**: Unified desktop UI, but drags in heavy runtimes (WebKitGTK/Chromium/C++ packaging) and still cannot bypass GNOME Wayland clipboard restrictions.
- **React + Vite for the guest web page**: Overkill for a single-screen emergency/guest clipboard page embedded inside a static binary.

## Consequences

- Four client languages (Go, Swift for iOS, Kotlin for Android, TypeScript for Guest Web) must stay protocol-compatible via `spec/` and `spec/crypto-test-vectors.json`.
- macOS distribution targets Homebrew / DMG (with the `airclipboard` binary bundled in `.app`), trading away strict Mac App Store sandboxing in exchange for a single desktop sync engine.
- The Go daemon's macOS clipboard adapter inspects `NSPasteboard` concealed/transient types natively so password managers are skipped even when running headless without the GUI shell.
