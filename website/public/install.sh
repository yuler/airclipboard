#!/bin/sh
# AirClipboard installer.
#   curl -fsSL https://airclipboard.yuler.dev/install.sh | sh
# macOS: installs AirClipboard.app into /Applications and links the bundled airclipboard CLI.
# Linux: installs the airclipboard CLI.
# The CLI lands in ~/.local/bin. Re-running upgrades in place.
# Env: AIRCLIPBOARD_VERSION=X.Y.Z pins a desktop release (default: releases/desktop/latest.json).
set -eu

REPO=yuler/airclipboard
BIN_DIR=$HOME/.local/bin
APP_ID=dev.yuler.airclipboard
APP_DIR=/Applications/AirClipboard.app
DAEMON_LABEL=dev.yuler.airclipboard.daemon

say() { printf '%s\n' "$*"; }
die() { printf 'airclipboard install: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"; }

tmp=""
mnt=""
cleanup() {
  if [ -n "$mnt" ]; then hdiutil detach -quiet "$mnt" >/dev/null 2>&1 || true; fi
  if [ -n "$tmp" ]; then rm -rf "$tmp"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

need curl
os=$(uname -s)
arch=$(uname -m)
case $os in
  Darwin) ;;
  Linux)
    case $arch in
      x86_64 | amd64) arch=amd64 ;;
      aarch64 | arm64) arch=arm64 ;;
      *) die "unsupported Linux architecture: $arch (supported: x86_64, aarch64)" ;;
    esac
    ;;
  *) die "unsupported OS: $os (supported: macOS, Linux)" ;;
esac

# AIRCLIPBOARD_LATEST_URL / AIRCLIPBOARD_DOWNLOAD_BASE: undocumented overrides for testing.
LATEST_URL=${AIRCLIPBOARD_LATEST_URL:-https://airclipboard.yuler.dev/releases/desktop/latest.json}

# json_get KEY < latest.json: string value of KEY (the file has one key per line).
json_get() {
  sed -n "s/^ *\"$1\": *\"\([^\"]*\)\".*/\1/p" | head -n 1
}

case $os in
  Darwin) asset_key=macos-dmg ;;
  Linux) asset_key=linux-$arch ;;
esac

version=${AIRCLIPBOARD_VERSION:-}
version=${version#desktop-}
version=${version#v}
if [ -n "${AIRCLIPBOARD_DOWNLOAD_BASE:-}" ] || [ -n "$version" ]; then
  [ -n "$version" ] || die "AIRCLIPBOARD_DOWNLOAD_BASE requires AIRCLIPBOARD_VERSION"
  base=${AIRCLIPBOARD_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/desktop-v$version}
  case $os in
    Darwin) asset_url=$base/AirClipboard-$version.dmg ;;
    Linux) asset_url=$base/airclipboard-$version-linux-$arch ;;
  esac
  sums_url=$base/SHA256SUMS
else
  latest=$(curl -fsSL "$LATEST_URL") || die "could not fetch the latest release from $LATEST_URL"
  version=$(printf '%s\n' "$latest" | json_get version)
  asset_url=$(printf '%s\n' "$latest" | json_get "$asset_key")
  sums_url=$(printf '%s\n' "$latest" | json_get sha256sums)
  [ -n "$version" ] && [ -n "$asset_url" ] && [ -n "$sums_url" ] ||
    die "$LATEST_URL has no $asset_key asset"
fi
asset=${asset_url##*/}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-install.XXXXXX")

# fetch URL NAME: download URL to $tmp/NAME.
fetch() {
  curl -fsSL -o "$tmp/$2" "$1" || die "download failed: $1"
}

verify() {
  expected=$(awk -v f="$1" '$2 == f || $2 == "*" f { print $1; exit }' "$tmp/SHA256SUMS")
  [ -n "$expected" ] || die "$1 is not listed in SHA256SUMS"
  if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum "$tmp/$1" | awk '{ print $1 }')
  else
    actual=$(shasum -a 256 "$tmp/$1" | awk '{ print $1 }')
  fi
  [ "$actual" = "$expected" ] || die "checksum mismatch for $1 (expected $expected, got $actual)"
}

app_running() {
  [ "$(osascript -e "application id \"$APP_ID\" is running" 2>/dev/null)" = "true" ]
}

install_macos() {
  need hdiutil
  need ditto
  major=$(sw_vers -productVersion | cut -d. -f1)
  [ "$major" -ge 14 ] || die "AirClipboard requires macOS 14 or later (found $(sw_vers -productVersion))"
  [ -w /Applications ] || die "/Applications is not writable by $(id -un); fix its permissions and re-run (this script does not use sudo)"
  if [ -e "$APP_DIR" ] && [ ! -w "$APP_DIR" ]; then
    die "$APP_DIR is not writable by $(id -un); remove it and re-run (this script does not use sudo)"
  fi

  dmg=$asset
  say "Downloading AirClipboard $version"
  fetch "$sums_url" SHA256SUMS
  fetch "$asset_url" "$dmg"
  verify "$dmg"

  was_running=0
  if app_running; then
    was_running=1
    say "Quitting AirClipboard"
    osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
    i=0
    while app_running && [ "$i" -lt 20 ]; do
      sleep 0.5
      i=$((i + 1))
    done
    ! app_running || die "AirClipboard did not quit; quit it manually and re-run"
  fi

  mnt=$tmp/mnt
  mkdir -p "$mnt"
  hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$mnt" "$tmp/$dmg" ||
    die "could not mount $dmg"
  [ -d "$mnt/AirClipboard.app" ] || die "AirClipboard.app not found in $dmg"
  rm -rf "$APP_DIR"
  ditto "$mnt/AirClipboard.app" "$APP_DIR"
  hdiutil detach -quiet "$mnt" >/dev/null 2>&1 || true
  mnt=""
  say "Installed $APP_DIR"

  mkdir -p "$BIN_DIR"
  ln -sf "$APP_DIR/Contents/Helpers/airclipboard" "$BIN_DIR/airclipboard"

  # A registered background daemon keeps running the old binary until restarted.
  target=gui/$(id -u)/$DAEMON_LABEL
  if launchctl print "$target" >/dev/null 2>&1; then
    launchctl kickstart -k "$target" >/dev/null 2>&1 || true
  fi
  if [ "$was_running" = 1 ]; then open "$APP_DIR"; fi
}

install_linux() {
  say "Downloading airclipboard $version ($arch)"
  fetch "$sums_url" SHA256SUMS
  fetch "$asset_url" "$asset"
  verify "$asset"
  mkdir -p "$BIN_DIR"
  chmod 755 "$tmp/$asset"
  mv -f "$tmp/$asset" "$BIN_DIR/airclipboard"
}

case $os in
  Darwin) install_macos ;;
  Linux) install_linux ;;
esac

say "Installed $("$BIN_DIR/airclipboard" --version) -> $BIN_DIR/airclipboard"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    say "Note: $BIN_DIR is not on your PATH. Add this to your shell profile:"
    say "  export PATH=\"\$HOME/.local/bin:\$PATH\""
    ;;
esac
