# Shared macOS Developer ID signing helpers used by macos-release.sh and macos-install.sh.
# Callers should define `log()` and `die()` (or rely on the defaults below).

MACOS_SIGN_CRED_VARS=(
  MACOS_CERTIFICATE
  MACOS_CERTIFICATE_PASSWORD
  MACOS_DEVELOPER_ID_G2_CA_BASE64
  APPLE_TEAM_ID
)

MACOS_NOTARY_CRED_VARS=(
  APP_STORE_CONNECT_KEY_ID
  APP_STORE_CONNECT_ISSUER_ID
  APP_STORE_CONNECT_API_KEY_BASE64
)

if ! declare -F log >/dev/null 2>&1; then
  log() { printf '==> %s\n' "$*" >&2; }
fi
if ! declare -F die >/dev/null 2>&1; then
  die() { printf 'error: %s\n' "$*" >&2; exit 1; }
fi

KEYCHAIN=""
ORIG_KEYCHAINS=()
IDENTITY=""

# Load credentials from ENV_FILE, <root>/.env, or the main worktree's .env.
macos_load_env() {
  local root=$1
  local env_file=${ENV_FILE:-$root/.env}
  if [[ -z ${ENV_FILE:-} && ! -f $env_file ]]; then
    local common_dir
    common_dir=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
    if [[ -n $common_dir && -f "$(dirname "$common_dir")/.env" ]]; then
      env_file="$(dirname "$common_dir")/.env"
    fi
  fi
  if [[ -f $env_file ]]; then
    log "Loading credentials from $env_file"
    set -a
    # shellcheck disable=SC1090
    source "$env_file"
    set +a
  fi
}

# Derive VERSION, BUNDLE_VERSION, and BUILD_NUMBER (Beijing time YYYYMMDDHHMM).
macos_resolve_version() {
  local root=$1
  VERSION=${VERSION:-$(git -C "$root" describe --tags --match 'desktop-v[0-9]*' 2>/dev/null || true)}
  VERSION=${VERSION#desktop-}
  VERSION=${VERSION#v}
  VERSION=${VERSION:-0.0.0-dev}
  BUNDLE_VERSION=${VERSION%%[-+]*}
  [[ $BUNDLE_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must start with X.Y.Z (got '$VERSION')"
  BUILD_NUMBER=${BUILD_NUMBER:-$(TZ=Asia/Shanghai date +%Y%m%d%H%M)}
  [[ $BUILD_NUMBER =~ ^[0-9]+$ ]] || die "BUILD_NUMBER must be digits (got '$BUILD_NUMBER')"
}

# Temporary keychain holding the Developer ID identity + G2 intermediate; removed via macos_cleanup_signing_keychain.
macos_setup_signing_keychain() {
  local work=$1
  local pw p12=$work/cert.p12 ca=$work/g2.cer line
  pw=$(openssl rand -hex 24)
  KEYCHAIN=$work/signing.keychain-db
  ORIG_KEYCHAINS=()
  while IFS= read -r line; do
    line=${line#*\"}
    ORIG_KEYCHAINS+=("${line%\"*}")
  done < <(security list-keychains -d user)

  printf '%s' "$MACOS_CERTIFICATE" | base64 -D >"$p12"
  printf '%s' "$MACOS_DEVELOPER_ID_G2_CA_BASE64" | base64 -D >"$ca"
  security create-keychain -p "$pw" "$KEYCHAIN"
  security set-keychain-settings -lut 21600 "$KEYCHAIN"
  security unlock-keychain -p "$pw" "$KEYCHAIN"
  security import "$p12" -k "$KEYCHAIN" -f pkcs12 -P "$MACOS_CERTIFICATE_PASSWORD" \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null
  # The p12 may already carry the intermediate, in which case this import reports a duplicate.
  security import "$ca" -k "$KEYCHAIN" >/dev/null 2>&1 || log "G2 intermediate already in keychain"
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$KEYCHAIN" >/dev/null
  security list-keychains -d user -s "$KEYCHAIN" ${ORIG_KEYCHAINS[@]+"${ORIG_KEYCHAINS[@]}"}
  rm -f "$p12" "$ca"

  IDENTITY=$(security find-identity -v -p codesigning "$KEYCHAIN" |
    awk -v team="($APPLE_TEAM_ID)" '/Developer ID Application/ && index($0, team) { print $2; exit }')
  [[ -n $IDENTITY ]] || die "no 'Developer ID Application' identity for team $APPLE_TEAM_ID in certificate"
}

macos_cleanup_signing_keychain() {
  if [[ -n $KEYCHAIN ]]; then
    security list-keychains -d user -s ${ORIG_KEYCHAINS[@]+"${ORIG_KEYCHAINS[@]}"} || true
    security delete-keychain "$KEYCHAIN" 2>/dev/null || true
    KEYCHAIN=""
  fi
}

macos_codesign() {
  if ((${SIGNED:-1})); then
    codesign --force --timestamp --sign "$IDENTITY" --keychain "$KEYCHAIN" "$@"
  else
    codesign --force --timestamp=none --sign - "$@"
  fi
}

# Generate an amber DEV-badged AppIconDev.icns and apply it to a built .app bundle before signing.
macos_apply_dev_icon() {
  local app=$1 root=$2 work=$3
  local src_png="$root/macos/AirClipboard/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png"
  if [[ ! -f "$src_png" ]]; then
    return 0
  fi

  local dev_png="$work/AppIconDev.png"
  local iconset="$work/AppIconDev.iconset"
  local icns="$work/AppIconDev.icns"

  swift "$root/scripts/macos-dev-icon.swift" "$src_png" "$dev_png"
  rm -rf "$iconset"
  mkdir -p "$iconset"

  local spec size name
  for spec in \
    "16 icon_16x16.png" \
    "32 icon_16x16@2x.png" \
    "32 icon_32x32.png" \
    "64 icon_32x32@2x.png" \
    "128 icon_128x128.png" \
    "256 icon_128x128@2x.png" \
    "256 icon_256x256.png" \
    "512 icon_256x256@2x.png" \
    "512 icon_512x512.png" \
    "1024 icon_512x512@2x.png"; do
    size=${spec%% *}
    name=${spec#* }
    sips -z "$size" "$size" "$dev_png" --out "$iconset/$name" >/dev/null
  done

  iconutil -c icns "$iconset" -o "$icns"
  cp "$icns" "$app/Contents/Resources/AppIconDev.icns"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$app/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIconDev" "$app/Contents/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIconDev" "$app/Contents/Info.plist"
}

# Inside-out codesign of AirClipboard.app / AirClipboard Dev.app (bundled daemon, Sparkle helpers, and app bundle).
macos_sign_app() {
  local app=$1
  local bundle_id
  bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Contents/Info.plist" 2>/dev/null || echo "dev.yuler.airclipboard")
  macos_codesign --options runtime --identifier "${bundle_id}.daemon" "$app/Contents/Helpers/airclipboard"
  # Sparkle ships pre-built helpers; re-sign them with our identity (inside-out) so verification/notarization accepts them.
  local sparkle=$app/Contents/Frameworks/Sparkle.framework/Versions/B
  if [[ -d $sparkle ]]; then
    local f
    for f in "$sparkle/XPCServices/"*.xpc "$sparkle/Autoupdate" "$sparkle/Updater.app"; do
      [[ -e $f ]] && macos_codesign --options runtime "$f"
    done
    macos_codesign --options runtime "$app/Contents/Frameworks/Sparkle.framework"
  fi
  macos_codesign --options runtime "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
}
