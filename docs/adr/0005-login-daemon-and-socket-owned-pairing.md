---
status: accepted
---

# Login-Started Daemon with Socket-Owned Pairing

On macOS the Headless Daemon runs as a per-user LaunchAgent (registered via `SMAppService` from the bundled `Contents/Helpers/airclipboard`), not as a child process of the menu bar UI Shell. The shell only attaches to the Unix socket, and if a compatible daemon (for example a Homebrew `airclipboard`) already answers, it uses that one instead of starting its own. The daemon also starts when the device is unpaired and exposes init, pair, pairing-URI, and reset operations over the socket, so no UI Shell ever reads the config file, handles the Master Secret directly, or shells out to CLI subcommands.

## Considered Options

- **Child process of the app**: Simpler lifecycle, but quitting the menu bar app silently stops sync, and it contradicts the headless-first daemon in ADR 0003.
- **Attach-only (`brew services`)**: No bundled lifecycle at all, which is too much setup for DMG users.
- **Shell runs `airclipboard init` / `airclipboard pair` subprocesses**: Avoids an unpaired daemon mode, but each UI Shell (macOS, Waybar, Windows) would reimplement pairing orchestration and touch secrets.

## Consequences

- `GET /status` must report `api_version` and `daemon_version` so a shell can detect an incompatible daemon and offer to replace it with the bundled one.
- The daemon must tolerate a missing config: socket up, sync loops idle, until pairing completes.
- The menu needs two exits: "Quit AirClipboard" (UI only) and "Stop Syncing & Quit" (unregister the LaunchAgent).
