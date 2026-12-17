#!/usr/bin/env bash
# Builds the release artifacts into macos/.build/release:
#   AirClipboard-<v>.dmg, airclipboard-<v>-linux-{amd64,arm64}, SHA256SUMS.
# Shared by `mise run macos:release` and .github/workflows/release.yml.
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
GO_PKG=github.com/yuler/airclipboard/cli/internal/daemon
CRED_VARS=(MACOS_CERTIFICATE MACOS_CERTIFICATE_PASSWORD MACOS_DEVELOPER_ID_G2_CA_BASE64
  APP_STORE_CONNECT_KEY_ID APP_STORE_CONNECT_ISSUER_ID APP_STORE_CONNECT_API_KEY_BASE64 APPLE_TEAM_ID)

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

ENV_FILE=${ENV_FILE:-$ROOT/.env}
if [[ -f $ENV_FILE ]]; then
  log "Loading credentials from $ENV_FILE"
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi

# ── Version ───────────────────────────────────────────────────────────────────
VERSION=${VERSION:-$(git -C "$ROOT" describe --tags --match 'desktop-v[0-9]*' 2>/dev/null || true)}
VERSION=${VERSION#desktop-}
VERSION=${VERSION#v}
VERSION=${VERSION:-0.0.0-dev}
BUNDLE_VERSION=${VERSION%%[-+]*}
[[ $BUNDLE_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must start with X.Y.Z (got '$VERSION')"
BUILD_NUMBER=${BUILD_NUMBER:-$(TZ=Asia/Shanghai date +%Y%m%d%H%M)}
[[ $BUILD_NUMBER =~ ^[0-9]+$ ]] || die "BUILD_NUMBER must be digits (got '$BUILD_NUMBER')"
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
KEYCHAIN=""
ORIG_KEYCHAINS=()

cleanup() {
  if [[ -n $KEYCHAIN ]]; then
    security list-keychains -d user -s ${ORIG_KEYCHAINS[@]+"${ORIG_KEYCHAINS[@]}"} || true
    security delete-keychain "$KEYCHAIN" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# Temporary keychain holding the Developer ID identity + G2 intermediate; removed on exit.
setup_keychain() {
  local pw p12=$WORK/cert.p12 ca=$WORK/g2.cer line
  pw=$(openssl rand -hex 24)
  KEYCHAIN=$WORK/signing.keychain-db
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

  P8=$WORK/AuthKey.p8
  printf '%s' "$APP_STORE_CONNECT_API_KEY_BASE64" | base64 -D >"$P8"
}

sign() {
  if ((SIGNED)); then
    codesign --force --timestamp --sign "$IDENTITY" --keychain "$KEYCHAIN" "$@"
  else
    codesign --force --timestamp=none --sign - "$@"
  fi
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
  MARKETING_VERSION="$BUNDLE_VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" VERSION="$VERSION" \
  SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

APP=$OUT/AirClipboard.app
ditto "$DD/Build/Products/Release/AirClipboard.app" "$APP"

log "Signing"
sign --options runtime --identifier dev.yuler.airclipboard.daemon "$APP/Contents/Helpers/airclipboard"
# Sparkle ships pre-built helpers; re-sign them with our identity (inside-out) so notarization accepts them.
SPARKLE=$APP/Contents/Frameworks/Sparkle.framework/Versions/B
if [[ -d $SPARKLE ]]; then
  for f in "$SPARKLE/XPCServices/"*.xpc "$SPARKLE/Autoupdate" "$SPARKLE/Updater.app"; do
    [[ -e $f ]] && sign --options runtime "$f"
  done
  sign --options runtime "$APP/Contents/Frameworks/Sparkle.framework"
fi
sign --options runtime "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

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
sign "$DMG"
if ((SIGNED)); then
  notarize "$DMG"
  xcrun stapler staple -q "$DMG"
fi

# ── Linux CLI ─────────────────────────────────────────────────────────────────
log "Bundling Omarchy plugin archive"
(cd "$ROOT/cli" && go generate ./internal/omarchy)
for arch in amd64 arm64; do
  log "Building airclipboard-$VERSION-linux-$arch"
  (cd "$ROOT/cli" && CGO_ENABLED=0 GOOS=linux GOARCH=$arch go build -trimpath \
    -ldflags "-s -w -X $GO_PKG.Version=$VERSION" -o "$OUT/airclipboard-$VERSION-linux-$arch" ./cmd/airclipboard)
done

(cd "$OUT" && shasum -a 256 "AirClipboard-$VERSION.dmg" "airclipboard-$VERSION-linux-amd64" \
  "airclipboard-$VERSION-linux-arm64" >SHA256SUMS)
log "Done: $OUT"
