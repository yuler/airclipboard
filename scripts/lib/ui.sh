# Shared terminal UI helpers built on gum, with plain-text fallback for non-TTY / CI.

is_interactive() {
  [[ -t 1 && -z "${CI:-}" ]] && command -v gum >/dev/null 2>&1
}

ui_header() {
  local title="$1"
  if is_interactive; then
    gum style --border rounded --border-foreground 63 --padding "0 2" --bold "$title"
  else
    printf '\n==> %s\n' "$title"
  fi
}

ui_step() {
  local msg="$1"
  if is_interactive; then
    gum log --level info "$msg"
  else
    printf '[INFO] %s\n' "$msg"
  fi
}

ui_ok() {
  local msg="$1"
  if is_interactive; then
    gum style --foreground 42 "✓ $msg"
  else
    printf '[OK] %s\n' "$msg"
  fi
}

ui_warn() {
  local msg="$1"
  if is_interactive; then
    gum log --level warn "$msg"
  else
    printf '[WARN] %s\n' "$msg" >&2
  fi
}

ui_err() {
  local msg="$1"
  if is_interactive; then
    gum log --level error "$msg"
  else
    printf '[ERROR] %s\n' "$msg" >&2
  fi
}

# Usage: ui_spin "Title" cmd arg1 arg2...
ui_spin() {
  local title="$1"
  shift
  if is_interactive; then
    gum spin --spinner dot --title "$title" --show-error -- "$@"
  else
    printf '[RUN] %s\n' "$title"
    "$@"
  fi
}

require_xcode() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    ui_err "macOS tasks require Darwin (macOS)."
    exit 1
  fi
  if ! command -v xcodebuild >/dev/null 2>&1; then
    ui_err "xcodebuild not found. Install Xcode and run: xcode-select --install"
    exit 1
  fi
}
