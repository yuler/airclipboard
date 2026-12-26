# AirClipboard Omarchy Shell Plugin

Native [Omarchy](https://omarchy.org/) Shell (Quickshell) bar widget for `airclipboard`. Follows the active Omarchy theme, corners, motion, and language live.

## Prerequisites

- `airclipboard` CLI/daemon installed on `PATH` (e.g. `~/.local/bin/airclipboard`)
- `wl-clipboard` (`wl-copy` / `wl-paste`)
- Python 3 (standard library only, used by `daemon_bridge.py` for Unix socket HTTP + SSE)

## Install

### Recommended (via `airclipboard` CLI)

If you installed `airclipboard` on Omarchy via `curl -fsSL https://airclipboard.yuler.dev/install.sh | sh`, the Omarchy plugin, app launcher entry (with the AirClipboard icon), and `systemd --user` daemon are configured automatically.

You can also manage them directly at any time:

```bash
airclipboard omarchy install     # Install plugin, enable bar widget, add .desktop launcher, enable systemd daemon
airclipboard omarchy status      # Inspect plugin, bar widget, launcher, and daemon status
airclipboard omarchy uninstall   # Remove plugin, bar widget, launcher, and systemd service
```

Open the AirClipboard panel from the bar icon, from the **Apps** launcher (`Super + Space` → `AirClipboard`), or via `omarchy-shell shell summon airclipboard`.

### Local development (switch between local dev and production)

Switch both the CLI binary (`~/.local/bin/airclipboard`) and the Omarchy plugin (`~/.config/omarchy/plugins/airclipboard`) to the current repo/worktree:

```bash
mise run dev:local    # Build dev CLI + link local plugin, restart systemd daemon, rescan Omarchy Shell
mise run dev:status   # Show whether CLI, daemon, and plugin are running dev or prod
mise run dev:prod     # Restore production CLI + install latest production plugin, restart daemon, rescan
```

Or manage each piece independently:

- CLI only: `mise run cli:install` / `mise run cli:install:prod` / `mise run cli:status`
- Plugin only: `mise run omarchy:install` / `mise run omarchy:install:prod` / `mise run omarchy:reload` (pass `-- --restart` for a full shell restart) / `mise run omarchy:check`

When running in dev mode, the bar icon tooltip includes `[DEV]`, and the panel and unified clipboard overlay show a compact bottom-right **DEV** badge with the linked git `branch@commit`, dirty state, and a quick **Reload** button. Production builds show a subtle version label there instead.

## Features

- **Bar icon**: Reflects live connection state (connected, paused, offline, guest active, port conflict). Left-click opens the panel; middle-click toggles Pause/Resume.
- **Unpaired onboarding**: Create a new channel or paste a Pairing URI from another device.
- **Main panel**: Status badge, Pause/Resume, connected devices, current clipboard preview with Push/Pull, recent memory-only payloads (click to copy back).
- **Pair QR**: In-process QR code rendering (Master Secret never touches subprocess arguments), URI copy, and confirmed Reset Key.
- **Guest Share**: Write-Only and Read-Once ephemeral browser links with QR code, live countdown, copy, and close.
- **Notifications**: Optional desktop notifications on clipboard receive and device connect (sender + route only, never clipboard plaintext).
