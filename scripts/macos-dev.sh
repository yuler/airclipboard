#!/usr/bin/env bash
# Builds Debug "AirClipboard Dev.app" under macos/.build/ (never touching /Applications)
# with isolated bundle ID (dev.yuler.airclipboard.dev), Dev-badged icon, and -dev data dir.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_DIR="$ROOT_DIR/macos"
BUILD_DIR="$MACOS_DIR/.build"
DD="$BUILD_DIR/dd"
BUILT_APP="$DD/Build/Products/Debug/AirClipboard.app"
APP_PATH="$BUILD_DIR/AirClipboard Dev.app"

# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

log() { ui_step "$*"; }
die() { ui_err "$*"; exit 1; }

# shellcheck source=lib/macos-sign.sh
source "$ROOT_DIR/scripts/lib/macos-sign.sh"

require_xcode

ui_header "AirClipboard macOS Dev"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-dev.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

ui_spin "Generating Xcode project (xcodegen)..." bash -c "cd '$MACOS_DIR' && xcodegen generate"
ui_spin "Building AirClipboard Dev (Debug)..." xcodebuild \
  -project "$MACOS_DIR/AirClipboard.xcodeproj" \
  -scheme AirClipboard \
  -configuration Debug \
  -derivedDataPath "$DD" \
  -destination "platform=macOS,arch=$(uname -m)" \
  ONLY_ACTIVE_ARCH=YES \
  APP_DISPLAY_NAME="AirClipboard Dev" \
  APP_BUNDLE_IDENTIFIER="dev.yuler.airclipboard.dev" \
  SPARKLE_PUBLIC_ED_KEY="" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

if [[ ! -d "$BUILT_APP" ]]; then
  die "Expected app bundle not found at: $BUILT_APP"
fi

if pgrep -f "$APP_PATH/Contents/MacOS/AirClipboard" >/dev/null 2>&1; then
  ui_step "Stopping running AirClipboard Dev instance..."
  pkill -f "$APP_PATH/Contents/MacOS/AirClipboard" >/dev/null 2>&1 || true
  sleep 0.4
fi

rm -rf "$APP_PATH"
ditto "$BUILT_APP" "$APP_PATH"

ui_step "Applying Dev icon & ad-hoc signing..."
macos_apply_dev_icon "$APP_PATH" "$ROOT_DIR" "$WORK"
# shellcheck disable=SC2034 # consumed by macos_codesign in lib/macos-sign.sh
SIGNED=0
macos_sign_app "$APP_PATH"

# Stop any running airclipboard daemon (including production/CLI daemons) so the Dev build
# launches and attaches to its own freshly bundled daemon.
launchctl bootout "gui/$(id -u)/dev.yuler.airclipboard.daemon" >/dev/null 2>&1 || true
if pgrep -f "airclipboard daemon" >/dev/null 2>&1; then
  ui_step "Stopping running airclipboard daemon so Dev uses bundled binary..."
  pkill -TERM -f "airclipboard daemon" >/dev/null 2>&1 || true
  for _ in {1..20}; do
    pgrep -f "airclipboard daemon" >/dev/null 2>&1 || break
    sleep 0.1
  done
fi

ui_step "Launching $APP_PATH"
open "$APP_PATH"
ui_ok "AirClipboard Dev is running from $APP_PATH."
