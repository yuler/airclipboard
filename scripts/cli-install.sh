#!/usr/bin/env bash
# Manage ~/.local/bin/airclipboard symlink between local build and cached production release.
# Usage:
#   scripts/cli-install.sh local [--release]
#   scripts/cli-install.sh prod [--update]
#   scripts/cli-install.sh status
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

REPO="${AIRCLIPBOARD_REPO:-yuler/airclipboard}"
BIN_DEST="${AIRCLIPBOARD_BIN_DEST:-$HOME/.local/bin/airclipboard}"
LOCAL_BIN="$ROOT_DIR/cli/.build/airclipboard"
PROD_CACHE_DIR="${AIRCLIPBOARD_PROD_CACHE_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/airclipboard/prod}"
PROD_CACHE_BIN="$PROD_CACHE_DIR/airclipboard"
LEGACY_BACKUP_BIN="${AIRCLIPBOARD_PROD_BACKUP_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/airclipboard/prod-backup}/airclipboard"
LATEST_URL="${AIRCLIPBOARD_CLI_LATEST_URL:-https://airclipboard.yuler.dev/releases/cli/latest.json}"
SERVICE_NAME="airclipboard.service"

git_dev_version() {
  local branch commit dirty=""
  branch="$(git -C "$ROOT_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")"
  commit="$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo "unknown")"
  if [[ -n "$(git -C "$ROOT_DIR" status --porcelain 2>/dev/null || true)" ]]; then
    dirty="-dirty"
  fi
  printf 'dev+%s@%s%s\n' "$branch" "$commit" "$dirty"
}

restart_daemon_service() {
  if [[ "$(uname -s)" != "Linux" ]] || ! command -v systemctl >/dev/null 2>&1; then
    return 0
  fi
  if systemctl --user cat "$SERVICE_NAME" >/dev/null 2>&1; then
    ui_step "Restarting $SERVICE_NAME..."
    if systemctl --user restart "$SERVICE_NAME"; then
      ui_ok "Restarted $SERVICE_NAME"
    else
      ui_warn "Failed to restart $SERVICE_NAME (check: systemctl --user status $SERVICE_NAME)"
    fi
  fi
}

preserve_existing_prod_if_needed() {
  # If BIN_DEST is a regular executable (not a symlink) and prod cache is empty, cache it first.
  if [[ -f "$BIN_DEST" && ! -L "$BIN_DEST" && ! -f "$PROD_CACHE_BIN" ]]; then
    mkdir -p "$PROD_CACHE_DIR"
    cp "$BIN_DEST" "$PROD_CACHE_BIN"
    chmod +x "$PROD_CACHE_BIN"
    ui_ok "Cached existing CLI binary to $PROD_CACHE_BIN"
  elif [[ -f "$LEGACY_BACKUP_BIN" && ! -f "$PROD_CACHE_BIN" ]]; then
    mkdir -p "$PROD_CACHE_DIR"
    mv "$LEGACY_BACKUP_BIN" "$PROD_CACHE_BIN"
    chmod +x "$PROD_CACHE_BIN"
    ui_ok "Migrated legacy prod backup to $PROD_CACHE_BIN"
  fi
}

cmd_local() {
  local release_mode=0
  for arg in "$@"; do
    case "$arg" in
      --release) release_mode=1 ;;
      *)
        ui_err "Unknown option for local: $arg (supported: --release)"
        exit 1
        ;;
    esac
  done

  local version ldflags
  version="$(git_dev_version)"
  if ((release_mode)); then
    ldflags="-s -w -X github.com/yuler/airclipboard/cli/internal/daemon.Version=${version} -X github.com/yuler/airclipboard/cli/internal/daemon.Channel=dev-release"
    ui_step "Building local CLI ($version, release)..."
  else
    ldflags="-X github.com/yuler/airclipboard/cli/internal/daemon.Version=${version} -X github.com/yuler/airclipboard/cli/internal/daemon.Channel=dev"
    ui_step "Building local CLI ($version, debug)..."
  fi

  (
    cd "$ROOT_DIR/cli"
    if [[ "$(uname -s)" == "Linux" ]]; then
      go generate ./internal/omarchy
    fi
    mkdir -p .build
    go build -ldflags "$ldflags" -o .build/airclipboard ./cmd/airclipboard
  )
  ui_ok "Built $LOCAL_BIN ($version)"

  mkdir -p "$(dirname "$BIN_DEST")"
  preserve_existing_prod_if_needed
  ln -sfn "$LOCAL_BIN" "$BIN_DEST"
  ui_ok "Linked $BIN_DEST -> $LOCAL_BIN"

  restart_daemon_service
}

resolve_platform_asset_key() {
  local os arch
  os="$(uname -s)"
  arch="$(uname -m)"
  case "$os" in
    Darwin) os="darwin" ;;
    Linux) os="linux" ;;
    *)
      ui_err "Unsupported OS: $os"
      exit 1
      ;;
  esac
  case "$arch" in
    x86_64 | amd64) arch="amd64" ;;
    aarch64 | arm64) arch="arm64" ;;
    *)
      ui_err "Unsupported architecture: $arch"
      exit 1
      ;;
  esac
  printf '%s-%s\n' "$os" "$arch"
}

download_prod_cli() {
  local asset_key work meta api_json bin_url sha_url resolved_version bin_name tmp_bin sha_file expected actual
  asset_key="$(resolve_platform_asset_key)"
  work="$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-cli-prod.XXXXXX")"
  # Keep the temp dir in a global and tolerate it being unset: a RETURN trap stays
  # installed after this function returns and fires again when the caller returns,
  # when the local $work is out of scope (unbound under set -u).
  DOWNLOAD_WORK="$work"
  trap 'rm -rf "${DOWNLOAD_WORK:-}"' RETURN

  ui_step "Resolving latest CLI release (${asset_key}) from ${REPO}..."
  if [[ -n "${VERSION:-}" ]]; then
    local v="${VERSION#cli-v}"
    v="${v#v}"
    resolved_version="$v"
    bin_url="https://github.com/${REPO}/releases/download/cli-v${v}/airclipboard-${v}-${asset_key}"
    sha_url="https://github.com/${REPO}/releases/download/cli-v${v}/SHA256SUMS"
  elif meta="$(curl -fsSL "$LATEST_URL" 2>/dev/null)" && [[ -n "$meta" ]]; then
    eval "$(python3 - "$meta" "$asset_key" <<'PY'
import json, shlex, sys
data = json.loads(sys.argv[1])
key = sys.argv[2]
assets = data.get("assets") or {}
print("resolved_version=" + shlex.quote(str(data.get("version") or "")))
print("bin_url=" + shlex.quote(str(assets.get(key) or "")))
print("sha_url=" + shlex.quote(str(assets.get("sha256sums") or "")))
PY
)"
  fi

  if [[ -z "${bin_url:-}" ]]; then
    api_json="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases?per_page=30")"
    eval "$(python3 - "$api_json" "$asset_key" <<'PY'
import json, re, shlex, sys
releases = json.loads(sys.argv[1])
key = sys.argv[2]
for rel in releases:
    if rel.get("draft") or rel.get("prerelease"):
        continue
    tag = rel.get("tag_name") or ""
    if not re.match(r"^cli-v\d+\.\d+\.\d+", tag):
        continue
    bin_url = sha_url = ""
    for a in rel.get("assets") or []:
        name = a.get("name") or ""
        if name.endswith("-" + key):
            bin_url = a.get("browser_download_url") or ""
        elif name == "SHA256SUMS":
            sha_url = a.get("browser_download_url") or ""
    if bin_url:
        print("resolved_version=" + shlex.quote(tag.removeprefix("cli-v")))
        print("bin_url=" + shlex.quote(bin_url))
        print("sha_url=" + shlex.quote(sha_url))
        sys.exit(0)
sys.exit(1)
PY
)" || {
      ui_err "Failed to resolve latest CLI release for ${asset_key} from ${REPO}."
      exit 1
    }
  fi

  bin_name="$(basename "$bin_url")"
  tmp_bin="$work/$bin_name"

  ui_step "Downloading ${bin_name} (${resolved_version})..."
  curl -fL --progress-bar "$bin_url" -o "$tmp_bin"

  if [[ -n "${sha_url:-}" ]]; then
    sha_file="$work/SHA256SUMS"
    if curl -fsSL "$sha_url" -o "$sha_file" 2>/dev/null; then
      expected="$(awk -v name="$bin_name" '$2 == name || $2 == ("*" name) { print $1; exit }' "$sha_file")"
      if [[ -n "$expected" ]]; then
        if command -v shasum >/dev/null 2>&1; then
          actual="$(shasum -a 256 "$tmp_bin" | awk '{ print $1 }')"
        else
          actual="$(sha256sum "$tmp_bin" | awk '{ print $1 }')"
        fi
        if [[ "$actual" != "$expected" ]]; then
          ui_err "SHA256 mismatch for ${bin_name} (expected ${expected}, got ${actual})."
          exit 1
        fi
        ui_ok "Verified SHA256 checksum."
      fi
    fi
  fi

  mkdir -p "$PROD_CACHE_DIR"
  mv "$tmp_bin" "$PROD_CACHE_BIN"
  chmod +x "$PROD_CACHE_BIN"
  ui_ok "Cached production CLI (${resolved_version}) at $PROD_CACHE_BIN"
}

cmd_prod() {
  local force_update=0
  for arg in "$@"; do
    case "$arg" in
      --update) force_update=1 ;;
      *)
        ui_err "Unknown option for prod: $arg (supported: --update)"
        exit 1
        ;;
    esac
  done

  mkdir -p "$(dirname "$BIN_DEST")"
  preserve_existing_prod_if_needed

  if ((force_update)) || [[ ! -x "$PROD_CACHE_BIN" ]]; then
    download_prod_cli
  else
    ui_step "Using cached production CLI at $PROD_CACHE_BIN (pass -- --update to refresh)"
  fi

  ln -sfn "$PROD_CACHE_BIN" "$BIN_DEST"
  ui_ok "Linked $BIN_DEST -> $PROD_CACHE_BIN"

  restart_daemon_service
}

cmd_status() {
  local ver=""
  if [[ -L "$BIN_DEST" ]]; then
    local target mode
    target="$(readlink -f "$BIN_DEST" 2>/dev/null || readlink "$BIN_DEST")"
    if [[ -x "$BIN_DEST" ]]; then
      ver="$("$BIN_DEST" --version 2>/dev/null | head -n 1 || true)"
    fi
    if [[ "$target" == "$PROD_CACHE_BIN" ]]; then
      mode="PROD (cached)"
    elif [[ "$target" == "$LOCAL_BIN" || "$target" == "$ROOT_DIR/"* ]]; then
      mode="LOCAL"
    else
      mode="EXTERNAL"
    fi
    printf 'CLI binary : %s (%s -> %s)\n' "$mode" "$BIN_DEST" "$target"
    [[ -n "$ver" ]] && printf '             %s\n' "$ver"
  elif [[ -x "$BIN_DEST" ]]; then
    ver="$("$BIN_DEST" --version 2>/dev/null | head -n 1 || true)"
    printf 'CLI binary : PROD (standalone %s)\n' "$BIN_DEST"
    [[ -n "$ver" ]] && printf '             %s\n' "$ver"
  else
    printf 'CLI binary : MISSING (%s)\n' "$BIN_DEST"
  fi

  if [[ -x "$PROD_CACHE_BIN" ]]; then
    local cver
    cver="$("$PROD_CACHE_BIN" --version 2>/dev/null | head -n 1 || true)"
    if [[ -n "$cver" ]]; then
      printf 'Prod cache : %s (%s)\n' "$PROD_CACHE_BIN" "$cver"
    else
      printf 'Prod cache : %s\n' "$PROD_CACHE_BIN"
    fi
  else
    printf 'Prod cache : none (%s)\n' "$PROD_CACHE_BIN"
  fi
}

subcommand="${1:-}"
if [[ -z "$subcommand" ]]; then
  ui_err "Usage: $0 <local|prod|status> [options]"
  exit 1
fi
shift

case "$subcommand" in
  local) cmd_local "$@" ;;
  prod) cmd_prod "$@" ;;
  status) cmd_status "$@" ;;
  *)
    ui_err "Unknown subcommand: $subcommand (expected: local, prod, status)"
    exit 1
    ;;
esac
