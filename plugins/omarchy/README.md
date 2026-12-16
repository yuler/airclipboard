# AirClipboard Omarchy Shell Plugin

Native [Omarchy](https://omarchy.org/) Shell (Quickshell) bar widget for `airclipboard`. Follows the active Omarchy theme, corners, motion, and language live.

## Prerequisites

- `airclipboard` CLI/daemon installed on `PATH` (e.g. `~/.local/bin/airclipboard`)
- `wl-clipboard` (`wl-copy` / `wl-paste`)
- Python 3 (standard library only, used by `daemon_bridge.py` for Unix socket HTTP + SSE)

## Install

1. Run the mise dev setup task (symlinks the plugin, enables it in the bar, rescans Omarchy Shell, and runs preflight checks):

   ```bash
   mise run plugin:omarchy:dev
   ```

   Other helper tasks: `plugin:omarchy:link`, `plugin:omarchy:unlink`, `plugin:omarchy:reload` (or `mise run plugin:omarchy:reload -- --restart`), and `plugin:omarchy:check`.

Or install manually:

1. Symlink the plugin into your Omarchy plugins directory:

   ```bash
   ln -sfn "$(pwd)/plugins/omarchy" ~/.config/omarchy/plugins/airclipboard
   ```

2. Add the widget to the bar in `~/.config/omarchy/shell.json` (under `bar.layout.right`):

   ```json
   {
     "id": "airclipboard"
   }
   ```

   Omarchy Shell hot-reloads `shell.json` and plugin files on save. If needed, trigger a rescan with `omarchy-shell shell rescanPlugins`.

## Optional: Autostart daemon with systemd

```bash
mkdir -p ~/.config/systemd/user
cp plugins/omarchy/systemd/airclipboard.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now airclipboard.service
```

## Features

- **Bar icon**: Reflects live connection state (connected, paused, offline, guest active, port conflict). Left-click opens the panel; middle-click toggles Pause/Resume.
- **Unpaired onboarding**: Create a new channel or paste a Pairing URI from another device.
- **Main panel**: Status badge, Pause/Resume, connected devices, current clipboard preview with Push/Pull, recent memory-only payloads (click to copy back).
- **Pair QR**: In-process QR code rendering (Master Secret never touches subprocess arguments), URI copy, and confirmed Reset Key.
- **Guest Share**: Write-Only and Read-Once ephemeral browser links with QR code, live countdown, copy, and close.
- **Notifications**: Optional desktop notifications on clipboard receive and device connect (sender + route only, never clipboard plaintext).
