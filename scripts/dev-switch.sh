#!/usr/bin/env bash
# Combined dev/prod switcher for CLI + Omarchy plugin (Linux).
# Delegates CLI symlink & prod-cache management to scripts/cli-install.sh.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

PLUGIN_DEST="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/airclipboard"
SERVICE_NAME="airclipboard.service"

cmd_local() {
  ui_header "Switch to Local Dev"
  "$ROOT_DIR/scripts/cli-install.sh" local "$@"

  if [[ "$(uname -s)" == "Linux" ]] && command -v omarchy-shell >/dev/null 2>&1; then
    "$ROOT_DIR/scripts/omarchy-plugin.sh" install
  else
    ui_warn "omarchy-shell not detected; skipped Omarchy plugin install."
  fi

  echo ""
  cmd_status
}

cmd_prod() {
  ui_header "Switch Back to Production"
  # Keep going if the CLI cannot be restored so the plugin is still restored.
  local cli_rc=0
  "$ROOT_DIR/scripts/cli-install.sh" prod "$@" || cli_rc=$?

  if [[ "$(uname -s)" == "Linux" ]] && command -v omarchy-shell >/dev/null 2>&1; then
    "$ROOT_DIR/scripts/omarchy-plugin.sh" install-prod
  else
    ui_warn "omarchy-shell not detected; skipped Omarchy plugin restore."
  fi

  echo ""
  cmd_status
  return "$cli_rc"
}

describe_git_dir() {
  local dir="$1"
  if ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    return 0
  fi
  local branch commit dirty=""
  branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "?")"
  commit="$(git -C "$dir" rev-parse --short HEAD 2>/dev/null || echo "?")"
  if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null || true)" ]]; then
    dirty="*"
  fi
  printf '%s@%s%s' "$branch" "$commit" "$dirty"
}

cmd_status() {
  ui_header "AirClipboard Dev / Prod Status"

  # 1. CLI binary + prod cache
  "$ROOT_DIR/scripts/cli-install.sh" status

  # 2. Systemd daemon
  if [[ "$(uname -s)" == "Linux" ]] && command -v systemctl >/dev/null 2>&1; then
    local state="not-installed"
    if systemctl --user cat "$SERVICE_NAME" >/dev/null 2>&1; then
      state="$(systemctl --user is-active "$SERVICE_NAME" 2>/dev/null || true)"
    fi
    local running_ver=""
    if command -v python3 >/dev/null 2>&1; then
      running_ver="$(python3 - <<'PY' 2>/dev/null || true
import http.client, json, os, socket
sock = os.environ.get("AIRCLIPBOARD_SOCKET", "").strip()
if not sock:
    sock = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state"), "airclipboard", "daemon.sock")
if not os.path.exists(sock):
    raise SystemExit(0)
class U(http.client.HTTPConnection):
    def connect(self):
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(1.5)
        s.connect(sock)
        self.sock = s
c = U("localhost", timeout=1.5)
c.request("GET", "/status")
r = c.getresponse()
if r.status == 200:
    print(json.loads(r.read().decode()).get("daemon_version", ""))
PY
)"
    fi
    if [[ -n "$running_ver" ]]; then
      printf 'Daemon     : %s (running: %s)\n' "$state" "$running_ver"
    else
      printf 'Daemon     : %s\n' "$state"
    fi
  fi

  # 3. Omarchy plugin
  if [[ -L "$PLUGIN_DEST" ]]; then
    local ptarget git_info
    ptarget="$(readlink -f "$PLUGIN_DEST" 2>/dev/null || readlink "$PLUGIN_DEST")"
    git_info="$(describe_git_dir "$ptarget")"
    if [[ -n "$git_info" ]]; then
      printf 'Plugin     : DEV  (%s -> %s [%s])\n' "$PLUGIN_DEST" "$ptarget" "$git_info"
    else
      printf 'Plugin     : DEV  (%s -> %s)\n' "$PLUGIN_DEST" "$ptarget"
    fi
  elif [[ -d "$PLUGIN_DEST" ]]; then
    local marker_ver=""
    if [[ -f "$PLUGIN_DEST/.airclipboard-managed" ]] && command -v python3 >/dev/null 2>&1; then
      marker_ver="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("version",""))' "$PLUGIN_DEST/.airclipboard-managed" 2>/dev/null || true)"
    fi
    if [[ -n "$marker_ver" ]]; then
      printf 'Plugin     : PROD (%s, managed %s)\n' "$PLUGIN_DEST" "$marker_ver"
    else
      printf 'Plugin     : PROD (%s)\n' "$PLUGIN_DEST"
    fi
  else
    printf 'Plugin     : NOT INSTALLED (%s)\n' "$PLUGIN_DEST"
  fi
}

subcommand="${1:-}"
if [[ -z "$subcommand" ]]; then
  ui_err "Usage: $0 <local|prod|status|cli-link|cli-prod>"
  exit 1
fi
shift

case "$subcommand" in
  local) cmd_local "$@" ;;
  prod) cmd_prod "$@" ;;
  status) cmd_status "$@" ;;
  cli-link) exec "$ROOT_DIR/scripts/cli-install.sh" local "$@" ;;
  cli-prod) exec "$ROOT_DIR/scripts/cli-install.sh" prod "$@" ;;
  *)
    ui_err "Unknown subcommand: $subcommand (expected: local, prod, status, cli-link, cli-prod)"
    exit 1
    ;;
esac
