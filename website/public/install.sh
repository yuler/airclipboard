#!/bin/sh
# AirClip installer.
#   curl -fsSL https://airclip.yuler.dev/install.sh | sh
# macOS: installs AirClip.app into /Applications and links the bundled airclip CLI.
# Linux: installs the airclip CLI.
# The CLI lands in ~/.local/bin. Re-running upgrades in place.
# Env: AIRCLIP_VERSION=X.Y.Z pins a release (default: latest).
set -eu

REPO=yuler/airclipboard
BIN_DIR=$HOME/.local/bin
APP_ID=dev.yuler.airclip
APP_DIR=/Applications/AirClip.app
DAEMON_LABEL=dev.yuler.airclip.daemon

say() { printf '%s\n' "$*"; }
die() { printf 'airclip install: %s\n' "$*" >&2; exit 1; }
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

version=${AIRCLIP_VERSION:-}
if [ -z "$version" ]; then
  latest=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest") ||
    die "could not resolve the latest release from GitHub"
  version=${latest##*/tag/}
  [ "$version" != "$latest" ] || die "no published release found at https://github.com/$REPO/releases"
fi
version=${version#v}
# AIRCLIP_DOWNLOAD_BASE: undocumented override for testing against local artifacts.
base=${AIRCLIP_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/v$version}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/airclip-install.XXXXXX")

fetch() {
  curl -fsSL -o "$tmp/$1" "$base/$1" || die "download failed: $base/$1"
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
  [ "$major" -ge 14 ] || die "AirClip requires macOS 14 or later (found $(sw_vers -productVersion))"
  [ -w /Applications ] || die "/Applications is not writable by $(id -un); fix its permissions and re-run (this script does not use sudo)"
  if [ -e "$APP_DIR" ] && [ ! -w "$APP_DIR" ]; then
    die "$APP_DIR is not writable by $(id -un); remove it and re-run (this script does not use sudo)"
  fi

  dmg=AirClip-$version.dmg
  say "Downloading AirClip $version"
  fetch SHA256SUMS
  fetch "$dmg"
  verify "$dmg"

  was_running=0
  if app_running; then
    was_running=1
    say "Quitting AirClip"
    osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
    i=0
    while app_running && [ "$i" -lt 20 ]; do
      sleep 0.5
      i=$((i + 1))
    done
    ! app_running || die "AirClip did not quit; quit it manually and re-run"
  fi

  mnt=$tmp/mnt
  mkdir -p "$mnt"
  hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$mnt" "$tmp/$dmg" ||
    die "could not mount $dmg"
  [ -d "$mnt/AirClip.app" ] || die "AirClip.app not found in $dmg"
  rm -rf "$APP_DIR"
  ditto "$mnt/AirClip.app" "$APP_DIR"
  hdiutil detach -quiet "$mnt" >/dev/null 2>&1 || true
  mnt=""
  say "Installed $APP_DIR"

  mkdir -p "$BIN_DIR"
  ln -sf "$APP_DIR/Contents/Helpers/airclip" "$BIN_DIR/airclip"

  # A registered background daemon keeps running the old binary until restarted.
  target=gui/$(id -u)/$DAEMON_LABEL
  if launchctl print "$target" >/dev/null 2>&1; then
    launchctl kickstart -k "$target" >/dev/null 2>&1 || true
  fi
  if [ "$was_running" = 1 ]; then open "$APP_DIR"; fi
}

install_linux() {
  asset=airclip-$version-linux-$arch
  say "Downloading airclip $version ($arch)"
  fetch SHA256SUMS
  fetch "$asset"
  verify "$asset"
  mkdir -p "$BIN_DIR"
  chmod 755 "$tmp/$asset"
  mv -f "$tmp/$asset" "$BIN_DIR/airclip"
}

case $os in
  Darwin) install_macos ;;
  Linux) install_linux ;;
esac

say "Installed $("$BIN_DIR/airclip" --version) -> $BIN_DIR/airclip"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    say "Note: $BIN_DIR is not on your PATH. Add this to your shell profile:"
    say "  export PATH=\"\$HOME/.local/bin:\$PATH\""
    ;;
esac
