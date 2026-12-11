#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_DIR="$ROOT_DIR/macos"
BUILD_DIR="$MACOS_DIR/.build"
APP_PATH="$BUILD_DIR/dd/Build/Products/Debug/AirClip.app"

# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

require_xcode

ui_header "AirClip macOS Dev"

ui_spin "Generating Xcode project (xcodegen)..." bash -c "cd '$MACOS_DIR' && xcodegen generate"
ui_spin "Building AirClip (Debug)..." xcodebuild \
  -project "$MACOS_DIR/AirClip.xcodeproj" \
  -scheme AirClip \
  -configuration Debug \
  -derivedDataPath "$BUILD_DIR/dd" \
  build

if [[ ! -d "$APP_PATH" ]]; then
  ui_err "Expected app bundle not found at: $APP_PATH"
  exit 1
fi

if pgrep -x AirClip >/dev/null 2>&1; then
  ui_step "Stopping running AirClip instance..."
  killall AirClip >/dev/null 2>&1 || true
  sleep 0.4
fi

ui_step "Launching $APP_PATH"
open "$APP_PATH"
ui_ok "AirClip is running."
