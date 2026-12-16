#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

SKIP_MACOS=false
for arg in "$@"; do
  case "$arg" in
    --skip-macos) SKIP_MACOS=true ;;
    *)
      ui_err "Unknown option: $arg"
      exit 1
      ;;
  esac
done

ui_header "AirClipboard Quality Check"

STEPS=("cli:check" "relay:check" "plugin:omarchy:check")
if [[ "$SKIP_MACOS" == "false" && "$(uname -s)" == "Darwin" ]] && command -v xcodebuild >/dev/null 2>&1; then
  STEPS+=("macos:test" "ios:check")
fi

FAILED=()
for task in "${STEPS[@]}"; do
  ui_step "Running $task..."
  if mise run "$task"; then
    ui_ok "$task passed"
  else
    ui_err "$task failed"
    FAILED+=("$task")
  fi
done

echo ""
if [[ "${#FAILED[@]}" -gt 0 ]]; then
  ui_err "Failed checks: ${FAILED[*]}"
  exit 1
fi

ui_ok "All checks passed (${STEPS[*]})."
