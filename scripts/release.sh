#!/usr/bin/env bash
# Interactive release tagger for desktop / cli / ios release lines.
# Fetches origin/main + tags, lets you pick one or more lines and bump or enter
# versions, previews commits since each previous tag, and pushes tags to origin.
# Usage: ./scripts/release.sh [--dry-run]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

RELEASE_LINES=(desktop cli ios)
DRY_RUN=false
MAX_COMMITS=10

usage() {
  cat <<'EOF'
Usage: scripts/release.sh [--dry-run]

Interactively tag and push one or more release lines (desktop, cli, ios)
pointing at origin/main.

Options:
  --dry-run   Preview planned tags and git commands without creating or pushing tags
  -h, --help  Show this help message
EOF
}

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      ui_err "Unknown option: $arg (try --help)"
      exit 1
      ;;
  esac
done

if ! command -v gum >/dev/null 2>&1; then
  ui_err "gum is not installed. Run: mise install"
  exit 1
fi

if [[ ! -t 0 || ! -t 1 ]]; then
  ui_err "Interactive release requires a TTY."
  exit 1
fi

latest_tag_for() {
  local line="$1"
  git -C "$ROOT_DIR" tag -l "${line}-v*" \
    | grep -E "^${line}-v[0-9]+\.[0-9]+\.[0-9]+$" \
    | sort -V \
    | tail -n 1 || true
}

bump_semver() {
  local base="$1" kind="$2" major minor patch
  IFS='.' read -r major minor patch <<<"$base"
  case "$kind" in
    patch) printf '%d.%d.%d\n' "$major" "$minor" $((patch + 1)) ;;
    minor) printf '%d.%d.%d\n' "$major" $((minor + 1)) 0 ;;
    major) printf '%d.%d.%d\n' $((major + 1)) 0 0 ;;
  esac
}

tag_exists() {
  git -C "$ROOT_DIR" rev-parse -q --verify "refs/tags/$1" >/dev/null 2>&1
}

repo_actions_url() {
  local remote url
  remote="$(git -C "$ROOT_DIR" remote get-url origin 2>/dev/null || true)"
  url="${remote%.git}"
  case "$url" in
    git@github.com:*)
      printf 'https://github.com/%s/actions\n' "${url#git@github.com:}"
      ;;
    https://github.com/*)
      printf '%s/actions\n' "$url"
      ;;
    *)
      printf 'https://github.com/yuler/airclipboard/actions\n'
      ;;
  esac
}

ui_header "AirClipboard Release"

ui_spin "Fetching origin/main and tags..." git -C "$ROOT_DIR" fetch origin main --tags --quiet

TARGET_SHA="$(git -C "$ROOT_DIR" rev-parse --short origin/main)"
TARGET_SUBJECT="$(git -C "$ROOT_DIR" log -1 --format=%s origin/main)"
ui_step "Target commit: origin/main ($TARGET_SHA) $TARGET_SUBJECT"

CHOICES=()
for line in "${RELEASE_LINES[@]}"; do
  prev="$(latest_tag_for "$line")"
  if [[ -n "$prev" ]]; then
    CHOICES+=("$(printf '%-9s (current: %s)' "$line" "$prev")")
  else
    CHOICES+=("$(printf '%-9s (current: none)' "$line")")
  fi
done

echo ""
selected_raw="$(
  gum choose --no-limit --show-help \
    --cursor-prefix="[ ] " \
    --unselected-prefix="[ ] " \
    --selected-prefix="[✓] " \
    --cursor.foreground="63" \
    --selected.foreground="42" \
    --header "Select release line(s) (Space/Tab to toggle, Enter to confirm):" \
    "${CHOICES[@]}"
)" || exit 0

if [[ -z "$selected_raw" ]]; then
  ui_warn "No release lines selected."
  exit 0
fi

SELECTED_LINES=()
while IFS= read -r row; do
  [[ -n "$row" ]] || continue
  SELECTED_LINES+=("${row%% *}")
done <<<"$selected_raw"

PLANNED_TAGS=()
PLANNED_PREVS=()

for line in "${SELECTED_LINES[@]}"; do
  prev="$(latest_tag_for "$line")"
  if [[ -n "$prev" ]]; then
    base="${prev#"${line}-v"}"
    cur_label="$prev"
  else
    base="0.0.0"
    cur_label="none"
  fi

  next_patch="$(bump_semver "$base" patch)"
  next_minor="$(bump_semver "$base" minor)"
  next_major="$(bump_semver "$base" major)"

  while true; do
    echo ""
    choice="$(
      gum choose \
        --header "Select version for ${line} (current: ${cur_label}):" \
        "patch  -> ${line}-v${next_patch}" \
        "minor  -> ${line}-v${next_minor}" \
        "major  -> ${line}-v${next_major}" \
        "manual -> enter custom X.Y.Z"
    )" || exit 0

    case "$choice" in
      patch*) ver="$next_patch" ;;
      minor*) ver="$next_minor" ;;
      major*) ver="$next_major" ;;
      manual*)
        raw="$(
          gum input \
            --header "Enter version for ${line} (X.Y.Z):" \
            --prompt "${line}-v" \
            --placeholder "$next_patch" \
            --value "$next_patch"
        )" || exit 0
        ver="${raw#"${line}-"}"
        ver="${ver#v}"
        if [[ ! "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
          ui_err "Invalid version '$raw' (expected X.Y.Z)."
          continue
        fi
        ;;
    esac

    tag="${line}-v${ver}"
    if tag_exists "$tag"; then
      ui_err "Tag '$tag' already exists. Choose a different version."
      continue
    fi

    PLANNED_TAGS+=("$tag")
    PLANNED_PREVS+=("$prev")
    break
  done
done

echo ""
ui_header "Release Summary"
printf 'Target: origin/main (%s) %s\n' "$TARGET_SHA" "$TARGET_SUBJECT"

for i in "${!SELECTED_LINES[@]}"; do
  tag="${PLANNED_TAGS[$i]}"
  prev="${PLANNED_PREVS[$i]}"
  echo ""
  if [[ -n "$prev" ]]; then
    gum style --bold --foreground 63 "${tag} (previous: ${prev})"
    total="$(git -C "$ROOT_DIR" rev-list --count "${prev}..origin/main")"
    if [[ "$total" -eq 0 ]]; then
      printf '  (no new commits since %s)\n' "$prev"
    else
      git -C "$ROOT_DIR" log --oneline -n "$MAX_COMMITS" "${prev}..origin/main" | sed 's/^/  /'
      if [[ "$total" -gt "$MAX_COMMITS" ]]; then
        printf '  ... and %d more commit(s)\n' $((total - MAX_COMMITS))
      fi
    fi
  else
    gum style --bold --foreground 63 "${tag} (first release)"
    git -C "$ROOT_DIR" log --oneline -n 5 origin/main | sed 's/^/  /'
  fi
done

echo ""
if [[ "$DRY_RUN" == "true" ]]; then
  ui_warn "Dry run mode — no tags created or pushed."
  for tag in "${PLANNED_TAGS[@]}"; do
    printf '  git tag %s origin/main\n' "$tag"
  done
  printf '  git push origin %s\n' "${PLANNED_TAGS[*]}"
  exit 0
fi

if ! gum confirm "Create and push ${#PLANNED_TAGS[@]} tag(s) (${PLANNED_TAGS[*]}) to origin?"; then
  ui_warn "Cancelled."
  exit 0
fi

for tag in "${PLANNED_TAGS[@]}"; do
  git -C "$ROOT_DIR" tag "$tag" origin/main
  ui_ok "Created tag $tag at $TARGET_SHA"
done

ui_spin "Pushing tags to origin..." git -C "$ROOT_DIR" push origin "${PLANNED_TAGS[@]}"

ui_ok "Released: ${PLANNED_TAGS[*]}"
printf 'Actions: %s\n' "$(repo_actions_url)"
