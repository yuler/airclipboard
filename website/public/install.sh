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

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_BOLD=$(printf '\033[1m')
  C_DIM=$(printf '\033[2m')
  C_GREEN=$(printf '\033[32m')
  C_CYAN=$(printf '\033[36m')
  C_RESET=$(printf '\033[0m')
else
  C_BOLD=""
  C_DIM=""
  C_GREEN=""
  C_CYAN=""
  C_RESET=""
fi

if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then
  E_RED=$(printf '\033[31m')
  E_YELLOW=$(printf '\033[33m')
  E_RESET=$(printf '\033[0m')
else
  E_RED=""
  E_YELLOW=""
  E_RESET=""
fi

step() { printf '%s==>%s %s%s%s\n' "${C_CYAN}${C_BOLD}" "$C_RESET" "$C_BOLD" "$*" "$C_RESET"; }
info() { printf '    %s%s%s\n' "$C_DIM" "$*" "$C_RESET"; }
ok() { printf '%s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '%s⚠%s %s\n' "$E_YELLOW" "$E_RESET" "$*" >&2; }
die() { printf '%s✗%s airclipboard install: %s\n' "$E_RED" "$E_RESET" "$*" >&2; exit 1; }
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
  Darwin)
    platform_label="macOS ($arch)"
    asset_key=macos-dmg
    ;;
  Linux)
    case $arch in
      x86_64 | amd64) arch=amd64 ;;
      aarch64 | arm64) arch=arm64 ;;
      *) die "unsupported Linux architecture: $arch (supported: x86_64, aarch64)" ;;
    esac
    platform_label="Linux ($arch)"
    asset_key=linux-$arch
    ;;
  *) die "unsupported OS: $os (supported: macOS, Linux)" ;;
esac

# AIRCLIPBOARD_LATEST_URL / AIRCLIPBOARD_DOWNLOAD_BASE: undocumented overrides for testing.
LATEST_URL=${AIRCLIPBOARD_LATEST_URL:-https://airclipboard.yuler.dev/releases/desktop/latest.json}

# json_get KEY < latest.json: string value of KEY (the file has one key per line).
json_get() {
  sed -n "s/^ *\"$1\": *\"\([^\"]*\)\".*/\1/p" | head -n 1
}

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
  step "Checking latest AirClipboard release..."
  info "Source: $LATEST_URL"
  latest=$(curl -fsSL "$LATEST_URL") || die "could not fetch the latest release from $LATEST_URL"
  version=$(printf '%s\n' "$latest" | json_get version)
  asset_url=$(printf '%s\n' "$latest" | json_get "$asset_key")
  sums_url=$(printf '%s\n' "$latest" | json_get sha256sums)
  [ -n "$version" ] && [ -n "$asset_url" ] && [ -n "$sums_url" ] ||
    die "$LATEST_URL has no $asset_key asset"
fi
asset=${asset_url##*/}

step "Installing AirClipboard v$version for $platform_label"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-install.XXXXXX")

# fetch_quiet URL NAME: silently download metadata to $tmp/NAME.
fetch_quiet() {
  curl -fsSL -o "$tmp/$2" "$1" || die "download failed: $1"
}

# fetch_progress URL NAME: download release asset to $tmp/NAME with a progress bar on TTY.
fetch_progress() {
  if [ -t 2 ]; then
    curl -fL --progress-bar -o "$tmp/$2" "$1" || die "download failed: $1"
  else
    curl -fsSL -o "$tmp/$2" "$1" || die "download failed: $1"
  fi
}

verify() {
  step "Verifying SHA256 checksum"
  expected=$(awk -v f="$1" '$2 == f || $2 == "*" f { print $1; exit }' "$tmp/SHA256SUMS")
  [ -n "$expected" ] || die "$1 is not listed in SHA256SUMS"
  if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum "$tmp/$1" | awk '{ print $1 }')
  else
    actual=$(shasum -a 256 "$tmp/$1" | awk '{ print $1 }')
  fi
  [ "$actual" = "$expected" ] || die "checksum mismatch for $1 (expected $expected, got $actual)"
  ok "SHA256 verified ($(printf '%.12s' "$actual")...)"
}

app_running() {
  [ "$(osascript -e "application id \"$APP_ID\" is running" 2>/dev/null)" = "true" ]
}

was_running=0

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
  step "Downloading $dmg"
  info "URL: $asset_url"
  fetch_quiet "$sums_url" SHA256SUMS
  fetch_progress "$asset_url" "$dmg"
  verify "$dmg"

  if app_running; then
    was_running=1
    step "Quitting running AirClipboard"
    osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
    i=0
    while app_running && [ "$i" -lt 20 ]; do
      sleep 0.5
      i=$((i + 1))
    done
    ! app_running || die "AirClipboard did not quit; quit it manually and re-run"
    ok "AirClipboard quit"
  fi

  step "Installing $APP_DIR"
  mnt=$tmp/mnt
  mkdir -p "$mnt"
  info "Mounting $dmg..."
  hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$mnt" "$tmp/$dmg" ||
    die "could not mount $dmg"
  [ -d "$mnt/AirClipboard.app" ] || die "AirClipboard.app not found in $dmg"
  info "Copying AirClipboard.app to /Applications..."
  rm -rf "$APP_DIR"
  ditto "$mnt/AirClipboard.app" "$APP_DIR"
  hdiutil detach -quiet "$mnt" >/dev/null 2>&1 || true
  mnt=""
  ok "Installed $APP_DIR"

  step "Linking airclipboard CLI"
  mkdir -p "$BIN_DIR"
  ln -sf "$APP_DIR/Contents/Helpers/airclipboard" "$BIN_DIR/airclipboard"
  ok "Linked $BIN_DIR/airclipboard"

  # A registered background daemon keeps running the old binary until restarted.
  target=gui/$(id -u)/$DAEMON_LABEL
  if launchctl print "$target" >/dev/null 2>&1; then
    info "Restarting background daemon ($DAEMON_LABEL)..."
    launchctl kickstart -k "$target" >/dev/null 2>&1 || true
  fi
  if [ "$was_running" = 1 ]; then
    info "Relaunching AirClipboard..."
    open "$APP_DIR"
  fi
}

install_linux() {
  step "Downloading $asset"
  info "URL: $asset_url"
  fetch_quiet "$sums_url" SHA256SUMS
  fetch_progress "$asset_url" "$asset"
  verify "$asset"

  step "Installing airclipboard to $BIN_DIR/airclipboard"
  mkdir -p "$BIN_DIR"
  chmod 755 "$tmp/$asset"
  mv -f "$tmp/$asset" "$BIN_DIR/airclipboard"
  ok "Installed $BIN_DIR/airclipboard"
}

case $os in
  Darwin) install_macos ;;
  Linux) install_linux ;;
esac

installed_version=$("$BIN_DIR/airclipboard" --version 2>/dev/null || printf 'airclipboard %s' "$version")
printf '\n'
ok "AirClipboard installation complete ($installed_version)"
case $os in
  Darwin)
    info "App:  $APP_DIR"
    info "CLI:  $BIN_DIR/airclipboard"
    if [ "$was_running" = 0 ]; then
      info "Next: open $APP_DIR  or run  airclipboard --help"
    else
      info "Next: run  airclipboard --help"
    fi
    ;;
  Linux)
    info "CLI:  $BIN_DIR/airclipboard"
    info "Next: run  airclipboard --help"
    ;;
esac

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    printf '\n'
    warn "$BIN_DIR is not on your PATH. Add this to your shell profile:"
    # shellcheck disable=SC2016
    printf '  export PATH="$HOME/.local/bin:$PATH"\n' >&2
    ;;
esac
