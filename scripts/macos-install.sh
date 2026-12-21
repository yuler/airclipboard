#!/usr/bin/env bash
# Builds a Developer ID signed Release AirClipboard.app (skipping notarization and DMG),
# installs it to /Applications/AirClipboard.app, and launches it.
# Requires signing credentials in the environment or <repo>/.env (see .env.example).
# Env: VERSION, BUILD_NUMBER, ENV_FILE, INSTALL_DEST (default /Applications/AirClipboard.app),
#      SPARKLE_PUBLIC_ED_KEY.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
MACOS_DIR=$ROOT/macos
DD=$MACOS_DIR/.build/install-dd
INSTALL_DEST=${INSTALL_DEST:-/Applications/AirClipboard.app}

# shellcheck source=lib/ui.sh
source "$ROOT/scripts/lib/ui.sh"

log() { ui_step "$*"; }
die() { ui_err "$*"; exit 1; }

# shellcheck source=lib/macos-sign.sh
source "$ROOT/scripts/lib/macos-sign.sh"

require_xcode

ui_header "AirClipboard macOS Install"

macos_load_env "$ROOT"

missing=()
for v in "${MACOS_SIGN_CRED_VARS[@]}"; do
  [[ -z ${!v:-} ]] && missing+=("$v")
done
if ((${#missing[@]} > 0)); then
  die "missing required signing credentials (${missing[*]}); configure them in .env or the environment (see .env.example)"
fi

macos_resolve_version "$ROOT"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-install.XXXXXX")
cleanup() {
  macos_cleanup_signing_keychain
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# shellcheck disable=SC2034 # consumed by macos_codesign in lib/macos-sign.sh
SIGNED=1
ui_step "Setting up temporary Developer ID keychain..."
macos_setup_signing_keychain "$WORK"

ui_step "Building AirClipboard $VERSION ($BUILD_NUMBER, Release)..."
(cd "$MACOS_DIR" && xcodegen generate --quiet)
xcodebuild -quiet -project "$MACOS_DIR/AirClipboard.xcodeproj" -scheme AirClipboard -configuration Release \
  -derivedDataPath "$DD" -destination "platform=macOS,arch=$(uname -m)" ONLY_ACTIVE_ARCH=YES \
  MARKETING_VERSION="$BUNDLE_VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" VERSION="$VERSION" CHANNEL=desktop \
  SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

APP=$WORK/AirClipboard.app
ditto "$DD/Build/Products/Release/AirClipboard.app" "$APP"

ui_step "Signing with Developer ID..."
macos_sign_app "$APP"

if pgrep -x AirClipboard >/dev/null 2>&1; then
  ui_step "Stopping running AirClipboard..."
  killall AirClipboard >/dev/null 2>&1 || true
  for _ in {1..20}; do
    pgrep -x AirClipboard >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -x AirClipboard >/dev/null 2>&1; then
    killall -9 AirClipboard >/dev/null 2>&1 || true
  fi
fi

ui_step "Installing to $INSTALL_DEST..."
rm -rf "$INSTALL_DEST"
ditto "$APP" "$INSTALL_DEST"
xattr -dr com.apple.quarantine "$INSTALL_DEST" 2>/dev/null || true

# Restart any previously running bundled daemon so the new binary is picked up.
if pgrep -f "$INSTALL_DEST/Contents/Helpers/airclipboard" >/dev/null 2>&1; then
  ui_step "Restarting bundled daemon..."
  pkill -f "$INSTALL_DEST/Contents/Helpers/airclipboard" >/dev/null 2>&1 || true
  sleep 0.2
fi

ui_step "Launching $INSTALL_DEST..."
open "$INSTALL_DEST"
ui_ok "Installed and launched AirClipboard $VERSION ($BUILD_NUMBER) at $INSTALL_DEST."
