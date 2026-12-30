#!/usr/bin/env bash
# Builds local Release "AirClipboard Dev.app" (Canary isolation: dev.yuler.airclipboard.dev,
# DEV-badged icon, ~/Library/Application Support/airclipboard-dev), installs it to
# /Applications/AirClipboard Dev.app, and launches it without touching /Applications/AirClipboard.app.
# Uses Developer ID signing when credentials exist in .env/env; otherwise falls back to ad-hoc signing.
# Env: VERSION, BUILD_NUMBER, ENV_FILE, INSTALL_DEST (default /Applications/AirClipboard Dev.app).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
MACOS_DIR=$ROOT/macos
DD=$MACOS_DIR/.build/install-dd
INSTALL_DEST=${INSTALL_DEST:-/Applications/AirClipboard Dev.app}

# shellcheck source=lib/ui.sh
source "$ROOT/scripts/lib/ui.sh"

log() { ui_step "$*"; }
die() { ui_err "$*"; exit 1; }

# shellcheck source=lib/macos-sign.sh
source "$ROOT/scripts/lib/macos-sign.sh"

require_xcode

ui_header "AirClipboard macOS Install (Dev)"

macos_load_env "$ROOT"
macos_resolve_version "$ROOT"

# Sign with Developer ID if all signing credentials are available; otherwise ad-hoc sign.
set_count=0
for v in "${MACOS_SIGN_CRED_VARS[@]}"; do
  [[ -n ${!v:-} ]] && set_count=$((set_count + 1))
done
if ((set_count == ${#MACOS_SIGN_CRED_VARS[@]})); then
  # shellcheck disable=SC2034 # consumed by macos_codesign in lib/macos-sign.sh
  SIGNED=1
else
  # shellcheck disable=SC2034
  SIGNED=0
  ui_warn "Developer ID credentials not configured; using ad-hoc signing for local Dev install."
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-install.XXXXXX")
cleanup() {
  macos_cleanup_signing_keychain
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

if ((SIGNED)); then
  ui_step "Setting up temporary Developer ID keychain..."
  macos_setup_signing_keychain "$WORK"
fi

ui_step "Building AirClipboard Dev $VERSION ($BUILD_NUMBER, Release)..."
(cd "$MACOS_DIR" && xcodegen generate --quiet)
xcodebuild -quiet -project "$MACOS_DIR/AirClipboard.xcodeproj" -scheme AirClipboard -configuration Release \
  -derivedDataPath "$DD" -destination "platform=macOS,arch=$(uname -m)" ONLY_ACTIVE_ARCH=YES \
  MARKETING_VERSION="$BUNDLE_VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" VERSION="$VERSION" CHANNEL=dev \
  APP_DISPLAY_NAME="AirClipboard Dev" APP_BUNDLE_IDENTIFIER="dev.yuler.airclipboard.dev" \
  SPARKLE_PUBLIC_ED_KEY="" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

APP="$WORK/AirClipboard Dev.app"
ditto "$DD/Build/Products/Release/AirClipboard.app" "$APP"

ui_step "Applying Dev icon..."
macos_apply_dev_icon "$APP" "$ROOT" "$WORK"

ui_step "Signing ($([[ $SIGNED == 1 ]] && echo 'Developer ID' || echo 'ad-hoc'))..."
macos_sign_app "$APP"

if pgrep -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1; then
  ui_step "Stopping running AirClipboard Dev..."
  pkill -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1 || true
  for _ in {1..20}; do
    pgrep -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1; then
    pkill -9 -f "$INSTALL_DEST/Contents/MacOS/AirClipboard" >/dev/null 2>&1 || true
  fi
fi

ui_step "Installing to $INSTALL_DEST..."
rm -rf "$INSTALL_DEST"
ditto "$APP" "$INSTALL_DEST"
xattr -dr com.apple.quarantine "$INSTALL_DEST" 2>/dev/null || true

# Stop any running airclipboard daemon (including one launched by production AirClipboard.app
# or the standalone CLI) so the freshly installed Dev bundle launches its own bundled daemon.
launchctl bootout "gui/$(id -u)/dev.yuler.airclipboard.daemon" >/dev/null 2>&1 || true
if pgrep -f "airclipboard daemon" >/dev/null 2>&1; then
  ui_step "Stopping running airclipboard daemon so Dev uses bundled binary..."
  pkill -TERM -f "airclipboard daemon" >/dev/null 2>&1 || true
  for _ in {1..20}; do
    pgrep -f "airclipboard daemon" >/dev/null 2>&1 || break
    sleep 0.1
  done
fi

ui_step "Launching $INSTALL_DEST..."
open "$INSTALL_DEST"
ui_ok "Installed and launched AirClipboard Dev $VERSION ($BUILD_NUMBER) at $INSTALL_DEST."
