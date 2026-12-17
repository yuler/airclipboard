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

# Interactive multi-select supporting Space/Tab toggle, arrows/jk navigation, a=all, Enter=submit.
# Writes selected indices (0-based) to SELECTED_INDICES.
choose_multi() {
  local header="$1"
  shift
  local items=("$@")
  local count=${#items[@]}
  local cursor=0
  local selected=()
  local i key rest

  for ((i = 0; i < count; i++)); do
    selected+=(0)
  done

  local rendered=0
  draw_multi() {
    if ((rendered)); then
      printf '\033[%dA' $((count + 2)) >&2
    fi
    printf '\033[2K\033[38;5;99m%s\033[0m\n' "$header" >&2
    for ((i = 0; i < count; i++)); do
      local ptr="  " box="[ ]" color="" reset=$'\033[0m'
      if ((i == cursor)); then
        ptr=$'\033[38;5;63m> \033[0m'
      fi
      if ((selected[i] == 1)); then
        box="[✓]"
        color=$'\033[38;5;42m'
      elif ((i == cursor)); then
        color=$'\033[38;5;63m'
      fi
      printf '\033[2K%s%s%s %s%s\n' "$ptr" "$color" "$box" "${items[$i]}" "$reset" >&2
    done
    printf '\033[2K\033[2mspace toggle • ↑↓ navigate • a all • enter submit • esc cancel\033[0m\n' >&2
    rendered=1
  }

  local restore_cursor='printf "\033[?25h" >&2'
  trap "$restore_cursor; exit 130" INT TERM
  printf '\033[?25l' >&2
  draw_multi

  while true; do
    IFS= read -rsn1 key || { eval "$restore_cursor"; return 1; }
    case "$key" in
      " "|$'\t')
        selected[$cursor]=$((1 - selected[$cursor]))
        ;;
      "")
        break
        ;;
      k|K)
        cursor=$(((cursor - 1 + count) % count))
        ;;
      j|J)
        cursor=$(((cursor + 1) % count))
        ;;
      a|A)
        local all_on=1
        for ((i = 0; i < count; i++)); do
          ((selected[i] == 0)) && all_on=0 && break
        done
        local target=$((1 - all_on))
        for ((i = 0; i < count; i++)); do
          selected[$i]=$target
        done
        ;;
      q|Q)
        eval "$restore_cursor"
        trap - INT TERM
        return 1
        ;;
      $'\x1b')
        if IFS= read -rsn2 -t 0.05 rest; then
          case "$rest" in
            "[A") cursor=$(((cursor - 1 + count) % count)) ;;
            "[B") cursor=$(((cursor + 1) % count)) ;;
          esac
        else
          eval "$restore_cursor"
          trap - INT TERM
          return 1
        fi
        ;;
    esac
    draw_multi
  done

  eval "$restore_cursor"
  trap - INT TERM

  SELECTED_INDICES=()
  for ((i = 0; i < count; i++)); do
    if ((selected[i] == 1)); then
      SELECTED_INDICES+=("$i")
    fi
  done
  return 0
}

echo ""
if ! choose_multi "Select release line(s):" "${CHOICES[@]}"; then
  exit 0
fi

if [[ ${#SELECTED_INDICES[@]} -eq 0 ]]; then
  ui_warn "No release lines selected."
  exit 0
fi

SELECTED_LINES=()
for idx in "${SELECTED_INDICES[@]}"; do
  SELECTED_LINES+=("${RELEASE_LINES[$idx]}")
done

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
