#!/usr/bin/env bash
# Builds standalone CLI release artifacts into cli/.build/release:
#   airclipboard-<v>-linux-{amd64,arm64}, airclipboard-<v>-darwin-{amd64,arm64} (on macOS), SHA256SUMS.
# Shared by `mise run cli:release` and .github/workflows/release-cli.yml.
# Credentials come from the environment or <repo>/.env (see .env.example).
# On macOS with Developer ID credentials: signs darwin binaries (no notarization).
# Without credentials: ad-hoc signing on macOS (unless REQUIRE_SIGNING=1).
# Env: VERSION (X.Y.Z or cli-vX.Y.Z; default: git describe of cli-v* tags, else 0.0.0-dev),
#      OUT (default cli/.build/release), ENV_FILE (default <repo>/.env),
#      REQUIRE_SIGNING=1 to fail if Developer ID credentials are missing on macOS.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CLI_DIR=$ROOT/cli
OUT=${OUT:-$CLI_DIR/.build/release}
GO_PKG=github.com/yuler/airclipboard/cli/internal/daemon
CRED_VARS=(MACOS_CERTIFICATE MACOS_CERTIFICATE_PASSWORD MACOS_DEVELOPER_ID_G2_CA_BASE64 APPLE_TEAM_ID)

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
VERSION=${VERSION:-$(git -C "$ROOT" describe --tags --match 'cli-v[0-9]*' 2>/dev/null || true)}
VERSION=${VERSION#cli-}
VERSION=${VERSION#v}
VERSION=${VERSION:-0.0.0-dev}
SEMVER=${VERSION%%[-+]*}
[[ $SEMVER =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must start with X.Y.Z (got '$VERSION')"

HOST_OS=$(uname -s)

# ── Signing mode (macOS darwin binaries) ──────────────────────────────────────
SIGNED=0
if [[ $HOST_OS == Darwin ]]; then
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
elif [[ ${REQUIRE_SIGNING:-0} == 1 ]]; then
  die "REQUIRE_SIGNING=1 requires running on macOS to build and sign darwin binaries"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-cli-release.XXXXXX")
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
  security import "$ca" -k "$KEYCHAIN" >/dev/null 2>&1 || log "G2 intermediate already in keychain"
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$KEYCHAIN" >/dev/null
  security list-keychains -d user -s "$KEYCHAIN" ${ORIG_KEYCHAINS[@]+"${ORIG_KEYCHAINS[@]}"}
  rm -f "$p12" "$ca"

  IDENTITY=$(security find-identity -v -p codesigning "$KEYCHAIN" |
    awk -v team="($APPLE_TEAM_ID)" '/Developer ID Application/ && index($0, team) { print $2; exit }')
  [[ -n $IDENTITY ]] || die "no 'Developer ID Application' identity for team $APPLE_TEAM_ID in certificate"
}

sign_darwin() {
  local bin=$1
  if ((SIGNED)); then
    codesign --force --timestamp --options runtime --identifier dev.yuler.airclipboard.cli \
      --sign "$IDENTITY" --keychain "$KEYCHAIN" "$bin"
  else
    codesign --force --timestamp=none --sign - "$bin"
  fi
  codesign --verify --strict "$bin"
}

# ── Build ─────────────────────────────────────────────────────────────────────
rm -rf "$OUT"
mkdir -p "$OUT"
((SIGNED)) && setup_keychain

LDFLAGS="-s -w -X $GO_PKG.Version=$VERSION -X $GO_PKG.Channel=cli"
ARTIFACTS=()

log "Bundling Omarchy plugin archive"
(cd "$CLI_DIR" && go generate ./internal/omarchy)

for arch in amd64 arm64; do
  name="airclipboard-$VERSION-linux-$arch"
  log "Building $name"
  (cd "$CLI_DIR" && CGO_ENABLED=0 GOOS=linux GOARCH=$arch go build -trimpath \
    -ldflags "$LDFLAGS" -o "$OUT/$name" ./cmd/airclipboard)
  ARTIFACTS+=("$name")
done

if [[ $HOST_OS == Darwin ]]; then
  log "Building darwin binaries ($([[ $SIGNED == 1 ]] && echo 'Developer ID' || echo 'ad-hoc'))"
  for arch in arm64 amd64; do
    name="airclipboard-$VERSION-darwin-$arch"
    log "Building $name"
    (
      cd "$CLI_DIR"
      CGO_ENABLED=1 CGO_CFLAGS="-mmacosx-version-min=14.0" CGO_LDFLAGS="-mmacosx-version-min=14.0" \
        GOOS=darwin GOARCH=$arch go build -trimpath \
        -ldflags "$LDFLAGS" -o "$OUT/$name" ./cmd/airclipboard
    )
    sign_darwin "$OUT/$name"
    ARTIFACTS+=("$name")
  done
else
  log "Skipping darwin binaries (requires macOS for CGO Keychain/Pasteboard)"
fi

if command -v sha256sum >/dev/null 2>&1; then
  (cd "$OUT" && sha256sum "${ARTIFACTS[@]}" >SHA256SUMS)
else
  (cd "$OUT" && shasum -a 256 "${ARTIFACTS[@]}" >SHA256SUMS)
fi
log "Done: $OUT"
