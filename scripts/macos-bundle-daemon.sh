#!/usr/bin/env bash
set -euo pipefail

# Universal (arm64 + amd64) airclipboard into Contents/Helpers,
# and LaunchAgent plist into Contents/Library/LaunchAgents.
# Called by both `mise run macos:bundle-daemon` and Xcode's preBuildScripts.

# Ensure mise shims and Homebrew are reachable when invoked from Xcode's restricted environment.
export PATH="$HOME/.local/share/mise/shims:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_DIR="$ROOT_DIR/macos"
BUILD_DIR="$MACOS_DIR/.build"
DEST="${DEST:-$BUILD_DIR/stage}"
VERSION="${VERSION:-dev}"
CHANNEL="${CHANNEL:-$([[ $VERSION == dev ]] && echo dev || echo desktop)}"

export CGO_ENABLED=1
export CGO_CFLAGS="-mmacosx-version-min=14.0"
export CGO_LDFLAGS="-mmacosx-version-min=14.0"

mkdir -p "$DEST/Helpers" "$DEST/Library/LaunchAgents" "$BUILD_DIR"

LDFLAGS="-X github.com/yuler/airclipboard/cli/internal/daemon.Version=${VERSION} -X github.com/yuler/airclipboard/cli/internal/daemon.Channel=${CHANNEL}"

(
  cd "$ROOT_DIR/cli"
  GOOS=darwin GOARCH=arm64 go build -ldflags "$LDFLAGS" -o "$BUILD_DIR/airclipboard-arm64" ./cmd/airclipboard
  GOOS=darwin GOARCH=amd64 go build -ldflags "$LDFLAGS" -o "$BUILD_DIR/airclipboard-amd64" ./cmd/airclipboard
)

lipo -create -output "$DEST/Helpers/airclipboard" "$BUILD_DIR/airclipboard-arm64" "$BUILD_DIR/airclipboard-amd64"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --timestamp=none "$DEST/Helpers/airclipboard"
cp "$MACOS_DIR/LaunchAgent/dev.yuler.airclipboard.daemon.plist" "$DEST/Library/LaunchAgents/"
