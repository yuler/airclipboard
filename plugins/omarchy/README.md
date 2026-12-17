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

### Local development (symlink from repo)

1. Run the mise dev setup task (symlinks the plugin, enables it in the bar, rescans Omarchy Shell, and runs preflight checks):

   ```bash
   mise run plugin:omarchy:dev
   ```

   Other helper tasks: `plugin:omarchy:link`, `plugin:omarchy:unlink`, `plugin:omarchy:reload` (or `mise run plugin:omarchy:reload -- --restart`), `plugin:omarchy:sync` (refresh embedded CLI assets after editing plugin files), and `plugin:omarchy:check`.

## Features

- **Bar icon**: Reflects live connection state (connected, paused, offline, guest active, port conflict). Left-click opens the panel; middle-click toggles Pause/Resume.
- **Unpaired onboarding**: Create a new channel or paste a Pairing URI from another device.
- **Main panel**: Status badge, Pause/Resume, connected devices, current clipboard preview with Push/Pull, recent memory-only payloads (click to copy back).
- **Pair QR**: In-process QR code rendering (Master Secret never touches subprocess arguments), URI copy, and confirmed Reset Key.
- **Guest Share**: Write-Only and Read-Once ephemeral browser links with QR code, live countdown, copy, and close.
- **Notifications**: Optional desktop notifications on clipboard receive and device connect (sender + route only, never clipboard plaintext).
