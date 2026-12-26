#!/usr/bin/env bash
# Downloads the latest signed production AirClipboard.app DMG from GitHub Releases
# (yuler/airclipboard, desktop-v* line) and installs it to /Applications/AirClipboard.app.
# Env: VERSION (optional X.Y.Z to pin a specific release), INSTALL_DEST (default /Applications/AirClipboard.app),
#      REPO (default yuler/airclipboard).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/ui.sh
source "$ROOT/scripts/lib/ui.sh"

if [[ "$(uname -s)" != "Darwin" ]]; then
  ui_err "macos:install:prod requires macOS (Darwin)."
  exit 1
fi

REPO="${REPO:-yuler/airclipboard}"
INSTALL_DEST="${INSTALL_DEST:-/Applications/AirClipboard.app}"
LATEST_URL="${AIRCLIPBOARD_DESKTOP_LATEST_URL:-https://airclipboard.yuler.dev/releases/desktop/latest.json}"

ui_header "AirClipboard macOS Install (Production)"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-prod.XXXXXX")"
MNT=""
cleanup() {
  if [[ -n "$MNT" ]]; then
    hdiutil detach -quiet "$MNT" >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

resolve_release() {
  if [[ -n "${VERSION:-}" ]]; then
    local v="${VERSION#desktop-v}"
    v="${v#v}"
    DMG_URL="https://github.com/${REPO}/releases/download/desktop-v${v}/AirClipboard-${v}.dmg"
    SHA_URL="https://github.com/${REPO}/releases/download/desktop-v${v}/SHA256SUMS"
    RESOLVED_VERSION="$v"
    return 0
  fi

  local meta=""
  if meta="$(curl -fsSL "$LATEST_URL" 2>/dev/null)" && [[ -n "$meta" ]]; then
    eval "$(python3 - "$meta" <<'PY'
import json, shlex, sys
data = json.loads(sys.argv[1])
assets = data.get("assets") or {}
print("RESOLVED_VERSION=" + shlex.quote(str(data.get("version") or "")))
print("DMG_URL=" + shlex.quote(str(assets.get("macos-dmg") or "")))
print("SHA_URL=" + shlex.quote(str(assets.get("sha256sums") or "")))
PY
)"
    if [[ -n "${DMG_URL:-}" ]]; then
      return 0
    fi
  fi

  # Fallback: query GitHub Releases API directly.
  local api_json
  api_json="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases?per_page=30")"
  eval "$(python3 - "$api_json" <<'PY'
import json, re, shlex, sys
releases = json.loads(sys.argv[1])
for rel in releases:
    if rel.get("draft") or rel.get("prerelease"):
        continue
    tag = rel.get("tag_name") or ""
    if not re.match(r"^desktop-v\d+\.\d+\.\d+", tag):
        continue
    dmg = sha = ""
    for a in rel.get("assets") or []:
        name = a.get("name") or ""
        if re.match(r"^AirClipboard-.*\.dmg$", name):
            dmg = a.get("browser_download_url") or ""
        elif name == "SHA256SUMS":
            sha = a.get("browser_download_url") or ""
    if dmg:
        print("RESOLVED_VERSION=" + shlex.quote(tag.removeprefix("desktop-v")))
        print("DMG_URL=" + shlex.quote(dmg))
        print("SHA_URL=" + shlex.quote(sha))
        sys.exit(0)
sys.exit(1)
PY
)"
}

ui_step "Resolving latest desktop release from ${REPO}..."
resolve_release || {
  ui_err "Failed to resolve latest desktop release from ${REPO}."
  exit 1
}

DMG_NAME="$(basename "$DMG_URL")"
DMG_FILE="$WORK/$DMG_NAME"

ui_step "Downloading ${DMG_NAME} (${RESOLVED_VERSION})..."
curl -fL --progress-bar "$DMG_URL" -o "$DMG_FILE"

if [[ -n "${SHA_URL:-}" ]]; then
  SHA_FILE="$WORK/SHA256SUMS"
  if curl -fsSL "$SHA_URL" -o "$SHA_FILE" 2>/dev/null; then
    expected="$(awk -v name="$DMG_NAME" '$2 == name || $2 == ("*" name) { print $1; exit }' "$SHA_FILE")"
    if [[ -n "$expected" ]]; then
      actual="$(shasum -a 256 "$DMG_FILE" | awk '{ print $1 }')"
      if [[ "$actual" != "$expected" ]]; then
        ui_err "SHA256 mismatch for ${DMG_NAME} (expected ${expected}, got ${actual})."
        exit 1
      fi
      ui_ok "Verified SHA256 checksum."
    fi
  fi
fi

MNT="$WORK/mnt"
mkdir -p "$MNT"
ui_step "Mounting ${DMG_NAME}..."
hdiutil attach -nobrowse -readonly -quiet -mountpoint "$MNT" "$DMG_FILE"

SRC_APP="$MNT/AirClipboard.app"
if [[ ! -d "$SRC_APP" ]]; then
  ui_err "AirClipboard.app not found inside ${DMG_NAME}."
  exit 1
fi

if pgrep -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1; then
  ui_step "Stopping running production AirClipboard..."
  pkill -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1 || true
  for _ in {1..20}; do
    pgrep -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1; then
    pkill -9 -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1 || true
  fi
fi

ui_step "Installing to ${INSTALL_DEST}..."
rm -rf "$INSTALL_DEST"
ditto "$SRC_APP" "$INSTALL_DEST"
xattr -dr com.apple.quarantine "$INSTALL_DEST" 2>/dev/null || true

if pgrep -f "$INSTALL_DEST/Contents/Helpers/airclipboard" >/dev/null 2>&1; then
  ui_step "Restarting bundled production daemon..."
  pkill -f "$INSTALL_DEST/Contents/Helpers/airclipboard" >/dev/null 2>&1 || true
  sleep 0.2
fi

ui_step "Launching ${INSTALL_DEST}..."
open "$INSTALL_DEST"
ui_ok "Installed and launched production AirClipboard ${RESOLVED_VERSION} at ${INSTALL_DEST}."
