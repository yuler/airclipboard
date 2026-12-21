#!/usr/bin/env bash
# Builds the desktop release artifacts into macos/.build/release:
#   AirClipboard-<v>.dmg, SHA256SUMS.
# Shared by `mise run macos:release` and .github/workflows/release-desktop.yml.
# Credentials come from the environment or <repo>/.env (see .env.example).
# With all of them: Developer ID signing + notarization + stapling.
# Without any: ad-hoc signing, notarization skipped.
# Env: VERSION (X.Y.Z or desktop-vX.Y.Z; default: git describe of desktop-v* tags, else 0.0.0-dev), ENV_FILE (default <repo>/.env),
#      BUILD_NUMBER (CFBundleVersion; default: Beijing time YYYYMMDDHHMM),
#      REQUIRE_SIGNING=1 to fail instead of falling back to ad-hoc,
#      SPARKLE_PUBLIC_ED_KEY (embedded as SUPublicEDKey; without it the app's updater is disabled).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
MACOS_DIR=$ROOT/macos
OUT=$MACOS_DIR/.build/release
DD=$MACOS_DIR/.build/release-dd

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# shellcheck source=lib/macos-sign.sh
source "$ROOT/scripts/lib/macos-sign.sh"

CRED_VARS=("${MACOS_SIGN_CRED_VARS[@]}" "${MACOS_NOTARY_CRED_VARS[@]}")

macos_load_env "$ROOT"

# ── Version ───────────────────────────────────────────────────────────────────
macos_resolve_version "$ROOT"
DMG=$OUT/AirClipboard-$VERSION.dmg

# ── Signing mode ──────────────────────────────────────────────────────────────
set_count=0
for v in "${CRED_VARS[@]}"; do [[ -n ${!v:-} ]] && set_count=$((set_count + 1)); done
if ((set_count == ${#CRED_VARS[@]})); then
  SIGNED=1
elif ((set_count == 0)) && [[ ${REQUIRE_SIGNING:-0} != 1 ]]; then
  SIGNED=0
else
  missing=()
  for v in "${CRED_VARS[@]}"; do [[ -z ${!v:-} ]] && missing+=("$v"); done
  die "missing signing credentials: ${missing[*]}"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-release.XXXXXX")

cleanup() {
  macos_cleanup_signing_keychain
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

setup_keychain() {
  macos_setup_signing_keychain "$WORK"
  P8=$WORK/AuthKey.p8
  printf '%s' "$APP_STORE_CONNECT_API_KEY_BASE64" | base64 -D >"$P8"
}

notarize() {
  local file=$1 json=$WORK/notary.json status id
  log "Notarizing $(basename "$file") (this can take a few minutes)"
  xcrun notarytool submit "$file" --key "$P8" --key-id "$APP_STORE_CONNECT_KEY_ID" \
    --issuer "$APP_STORE_CONNECT_ISSUER_ID" --wait --output-format json >"$json" || true
  status=$(plutil -extract status raw -o - "$json" 2>/dev/null || echo unknown)
  if [[ $status != Accepted ]]; then
    id=$(plutil -extract id raw -o - "$json" 2>/dev/null || true)
    [[ -n $id ]] && xcrun notarytool log "$id" --key "$P8" --key-id "$APP_STORE_CONNECT_KEY_ID" \
      --issuer "$APP_STORE_CONNECT_ISSUER_ID" >&2 || true
    die "notarization of $(basename "$file") finished with status '$status'"
  fi
}

# ── Build ─────────────────────────────────────────────────────────────────────
rm -rf "$OUT" "$DD"
mkdir -p "$OUT"
((SIGNED)) && setup_keychain
log "Building AirClipboard $VERSION ($BUILD_NUMBER, $([[ $SIGNED == 1 ]] && echo 'Developer ID' || echo 'ad-hoc'))"

(cd "$MACOS_DIR" && xcodegen generate --quiet)
# Xcode signing is off; the bundle is signed below, inside-out.
xcodebuild -quiet -project "$MACOS_DIR/AirClipboard.xcodeproj" -scheme AirClipboard -configuration Release \
  -derivedDataPath "$DD" -destination 'generic/platform=macOS' \
  MARKETING_VERSION="$BUNDLE_VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" VERSION="$VERSION" CHANNEL=desktop \
  SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

APP=$OUT/AirClipboard.app
ditto "$DD/Build/Products/Release/AirClipboard.app" "$APP"

log "Signing"
macos_sign_app "$APP"

if ((SIGNED)); then
  ditto -c -k --keepParent "$APP" "$WORK/AirClipboard.zip"
  notarize "$WORK/AirClipboard.zip"
  xcrun stapler staple -q "$APP"
fi

log "Packaging $(basename "$DMG")"
mkdir -p "$WORK/dmg"
ditto "$APP" "$WORK/dmg/AirClipboard.app"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname AirClipboard -srcfolder "$WORK/dmg" -fs HFS+ -format UDZO -ov "$DMG"
macos_codesign "$DMG"
if ((SIGNED)); then
  notarize "$DMG"
  xcrun stapler staple -q "$DMG"
fi

(cd "$OUT" && shasum -a 256 "AirClipboard-$VERSION.dmg" >SHA256SUMS)
log "Done: $OUT"
