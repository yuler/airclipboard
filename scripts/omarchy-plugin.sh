#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

PLUGIN_ID="airclipboard"
PLUGIN_SRC="$ROOT_DIR/plugins/omarchy"
PLUGIN_DEST="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/$PLUGIN_ID"
BACKUP_DIR="${AIRCLIPBOARD_PROD_BACKUP_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/airclipboard/prod-backup}"
BACKUP_PLUGIN="$BACKUP_DIR/omarchy-plugin"

require_linux_omarchy() {
  if [[ "$(uname -s)" != "Linux" ]]; then
    ui_err "Omarchy plugin tasks require Linux."
    exit 1
  fi
  if ! command -v omarchy-shell >/dev/null 2>&1; then
    ui_err "omarchy-shell not found on PATH. Is Omarchy Shell installed?"
    exit 1
  fi
}

resolve_daemon_socket() {
  if [[ -n "${AIRCLIPBOARD_SOCKET:-}" ]]; then
    printf '%s\n' "$AIRCLIPBOARD_SOCKET"
    return
  fi
  local state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
  printf '%s/airclipboard/daemon.sock\n' "$state_home"
}

cmd_link() {
  require_linux_omarchy
  mkdir -p "$(dirname "$PLUGIN_DEST")"
  if [[ -e "$PLUGIN_DEST" && ! -L "$PLUGIN_DEST" ]]; then
    mkdir -p "$BACKUP_DIR"
    rm -rf "$BACKUP_PLUGIN"
    mv "$PLUGIN_DEST" "$BACKUP_PLUGIN"
    ui_ok "Backed up production plugin to $BACKUP_PLUGIN"
  fi
  ln -sfn "$PLUGIN_SRC" "$PLUGIN_DEST"
  ui_ok "Linked $PLUGIN_DEST -> $PLUGIN_SRC"

  ui_step "Rescanning Omarchy Shell plugins..."
  omarchy-shell -q shell rescanPlugins
  ui_ok "Omarchy Shell rescanned plugins"
}

cmd_prod() {
  require_linux_omarchy
  mkdir -p "$(dirname "$PLUGIN_DEST")"

  if [[ -e "$PLUGIN_DEST" && ! -L "$PLUGIN_DEST" ]]; then
    ui_ok "Plugin is already using production directory: $PLUGIN_DEST"
    return 0
  fi

  if [[ -d "$BACKUP_PLUGIN" ]]; then
    if [[ -L "$PLUGIN_DEST" ]]; then
      rm -f "$PLUGIN_DEST"
    fi
    mv "$BACKUP_PLUGIN" "$PLUGIN_DEST"
    ui_ok "Restored production plugin to $PLUGIN_DEST"
  elif command -v airclipboard >/dev/null 2>&1; then
    if [[ -L "$PLUGIN_DEST" ]]; then
      rm -f "$PLUGIN_DEST"
    fi
    ui_warn "No plugin backup found at $BACKUP_PLUGIN; installing embedded plugin via airclipboard..."
    airclipboard omarchy install --no-systemd --no-desktop
    return 0
  else
    ui_err "No production plugin backup found at $BACKUP_PLUGIN and airclipboard is not on PATH."
    exit 1
  fi

  ui_step "Rescanning Omarchy Shell plugins..."
  omarchy-shell -q shell rescanPlugins
  ui_ok "Omarchy Shell rescanned plugins"
}

cmd_unlink() {
  require_linux_omarchy
  if command -v omarchy-plugin-disable >/dev/null 2>&1; then
    if omarchy-plugin-disable "$PLUGIN_ID" >/dev/null 2>&1; then
      ui_ok "Disabled plugin '$PLUGIN_ID'"
    else
      ui_warn "Plugin '$PLUGIN_ID' was not enabled or not registered in Omarchy Shell"
    fi
  fi

  if [[ -L "$PLUGIN_DEST" ]]; then
    rm -f "$PLUGIN_DEST"
    ui_ok "Removed symlink $PLUGIN_DEST"
  elif [[ -e "$PLUGIN_DEST" ]]; then
    ui_err "$PLUGIN_DEST exists and is not a symlink; refusing to remove."
    exit 1
  else
    ui_warn "Symlink not present: $PLUGIN_DEST"
  fi

  omarchy-shell -q shell rescanPlugins
  ui_ok "Omarchy Shell rescanned plugins"
}

cmd_reload() {
  require_linux_omarchy
  local restart=false
  for arg in "$@"; do
    case "$arg" in
      --restart) restart=true ;;
      -h|--help)
        echo "Usage: mise run plugin:omarchy:reload [-- --restart]"
        return 0
        ;;
      *)
        ui_err "Unknown option: $arg"
        exit 1
        ;;
    esac
  done

  if [[ "$restart" == "true" ]]; then
    if ! command -v omarchy-restart-shell >/dev/null 2>&1; then
      ui_err "omarchy-restart-shell not found on PATH."
      exit 1
    fi
    ui_step "Restarting Omarchy Shell..."
    omarchy-restart-shell
    ui_ok "Omarchy Shell restarted"
  else
    ui_step "Rescanning Omarchy Shell plugins..."
    omarchy-shell shell rescanPlugins >/dev/null
    ui_ok "Omarchy Shell rescanned plugins (pass -- --restart for a full shell restart)"
  fi
}

cmd_dev() {
  ui_header "Omarchy Plugin Dev Setup"
  cmd_link

  if command -v omarchy-plugin-enable >/dev/null 2>&1; then
    ui_step "Enabling '$PLUGIN_ID' in Omarchy bar..."
    if omarchy-plugin-enable "$PLUGIN_ID" >/dev/null 2>&1; then
      ui_ok "Enabled '$PLUGIN_ID' in Omarchy bar"
    else
      ui_warn "Could not auto-enable '$PLUGIN_ID' (is Omarchy Shell running?)"
    fi
  else
    ui_warn "omarchy-plugin-enable not found; add {\"id\": \"$PLUGIN_ID\"} to ~/.config/omarchy/shell.json"
  fi

  # Preflight checks (non-fatal warnings)
  if ! command -v airclipboard >/dev/null 2>&1; then
    ui_warn "airclipboard binary not found on PATH. Build with 'mise run cli:build' or install to ~/.local/bin/airclipboard."
  fi

  if ! command -v wl-copy >/dev/null 2>&1 || ! command -v wl-paste >/dev/null 2>&1; then
    ui_warn "wl-clipboard (wl-copy/wl-paste) not found on PATH; clipboard copy/paste will not work."
  fi

  local sock
  sock="$(resolve_daemon_socket)"
  if [[ ! -S "$sock" ]]; then
    ui_warn "airclipboard daemon socket not found at $sock. Start it with 'mise run cli:dev' or systemd."
  else
    ui_ok "Daemon socket detected at $sock"
  fi

  if command -v python3 >/dev/null 2>&1; then
    local blocked_port=""
    blocked_port="$(python3 "$PLUGIN_SRC/daemon_bridge.py" ufw-check 47890 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin).get("blocked_port",0))' 2>/dev/null || echo 0)"
    if [[ "${blocked_port:-0}" != "0" ]]; then
      ui_warn "UFW is enabled and TCP port $blocked_port is not allowed. Run: sudo ufw allow ${blocked_port}/tcp comment 'AirClipboard'"
    fi
  fi
}

cmd_check() {
  local failed=false

  if ! command -v python3 >/dev/null 2>&1; then
    ui_err "python3 not found on PATH."
    exit 1
  fi

  ui_step "Checking manifest.json and i18n JSON syntax..."
  if python3 - "$PLUGIN_SRC" <<'PY'
import glob, json, os, sys
root = sys.argv[1]
files = [os.path.join(root, "manifest.json")] + sorted(glob.glob(os.path.join(root, "i18n", "*.json")))
for path in files:
    with open(path, "r", encoding="utf-8") as f:
        json.load(f)
PY
  then
    ui_ok "JSON files valid"
  else
    ui_err "Invalid JSON in plugins/omarchy"
    failed=true
  fi

  ui_step "Checking daemon_bridge.py syntax..."
  if python3 - "$PLUGIN_SRC/daemon_bridge.py" <<'PY'
import ast, pathlib, sys
path = pathlib.Path(sys.argv[1])
ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
PY
  then
    ui_ok "daemon_bridge.py syntax valid"
  else
    ui_err "daemon_bridge.py has syntax errors"
    failed=true
  fi

  if command -v omarchy-plugin-validate >/dev/null 2>&1; then
    ui_step "Running omarchy-plugin-validate..."
    if omarchy-plugin-validate "$PLUGIN_SRC"; then
      ui_ok "omarchy-plugin-validate passed"
    else
      ui_err "omarchy-plugin-validate failed"
      failed=true
    fi
  else
    ui_warn "omarchy-plugin-validate not installed; skipping manifest schema check"
  fi

  if command -v qmllint >/dev/null 2>&1; then
    ui_step "Running qmllint on QML files..."
    if qmllint "$PLUGIN_SRC"/*.qml; then
      ui_ok "qmllint passed"
    else
      ui_err "qmllint failed"
      failed=true
    fi
  else
    ui_warn "qmllint not installed; skipping QML lint"
  fi

  if [[ "$failed" == "true" ]]; then
    exit 1
  fi
}

subcommand="${1:-}"
if [[ -z "$subcommand" ]]; then
  ui_err "Usage: $0 <dev|link|prod|unlink|reload|check> [args...]"
  exit 1
fi
shift

case "$subcommand" in
  dev) cmd_dev "$@" ;;
  link) cmd_link "$@" ;;
  prod) cmd_prod "$@" ;;
  unlink) cmd_unlink "$@" ;;
  reload) cmd_reload "$@" ;;
  check) cmd_check "$@" ;;
  *)
    ui_err "Unknown subcommand: $subcommand (expected: dev, link, prod, unlink, reload, check)"
    exit 1
    ;;
esac
