#!/usr/bin/env bash
# Interactive single-screen TUI release tagger for desktop / cli / ios.
# Fetches origin/main + tags, lets you toggle lines and adjust versions in one
# table (patch/minor/major/custom/align), previews commits, and pushes tags.
# Usage: ./scripts/release.sh [--dry-run]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

RELEASE_LINES=(desktop cli ios)
BUMP_MODES=(patch minor major)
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

PREV_TAGS=()
BASE_VERS=()
ROW_SELECTED=()
ROW_MODE=()   # patch | minor | major | custom
ROW_CUSTOM=() # custom X.Y.Z when ROW_MODE == custom

for line in "${RELEASE_LINES[@]}"; do
  prev="$(latest_tag_for "$line")"
  PREV_TAGS+=("$prev")
  if [[ -n "$prev" ]]; then
    BASE_VERS+=("${prev#"${line}-v"}")
  else
    BASE_VERS+=("0.0.0")
  fi
  ROW_SELECTED+=(0)
  ROW_MODE+=("patch")
  ROW_CUSTOM+=("")
done

row_next_ver() {
  local idx="$1"
  if [[ "${ROW_MODE[$idx]}" == "custom" ]]; then
    printf '%s\n' "${ROW_CUSTOM[$idx]}"
  else
    bump_semver "${BASE_VERS[$idx]}" "${ROW_MODE[$idx]}"
  fi
}

cycle_mode() {
  local idx="$1" delta="$2"
  local cur="${ROW_MODE[$idx]}" pos=0
  case "$cur" in
    patch) pos=0 ;;
    minor) pos=1 ;;
    major) pos=2 ;;
    custom) pos=0 ;;
  esac
  pos=$(((pos + delta + ${#BUMP_MODES[@]}) % ${#BUMP_MODES[@]}))
  ROW_MODE[$idx]="${BUMP_MODES[$pos]}"
  ROW_SELECTED[$idx]=1
}

# Single-screen interactive release table.
run_release_table() {
  local count=${#RELEASE_LINES[@]}
  local cursor=0
  local status_msg=""
  local rendered=0
  local table_lines=$((count + 4)) # header + rows + status + 2 help lines
  local i key rest

  draw_table() {
    if ((rendered)); then
      printf '\033[%dA' "$table_lines" >&2
    fi
    printf '\033[2K      \033[1;38;5;99m%-10s %-16s %-18s %s\033[0m\n' "LINE" "CURRENT" "NEXT" "BUMP" >&2
    for ((i = 0; i < count; i++)); do
      local line="${RELEASE_LINES[$i]}"
      local cur="${PREV_TAGS[$i]:-none}"
      local ptr="  " box="[ ]" next="-" mode_lbl="-" color="" reset=$'\033[0m'
      if ((i == cursor)); then
        ptr=$'\033[38;5;63m> \033[0m'
      fi
      if ((ROW_SELECTED[i] == 1)); then
        box="[✓]"
        local nv
        nv="$(row_next_ver "$i")"
        next="${line}-v${nv}"
        mode_lbl="${ROW_MODE[$i]}"
        color=$'\033[38;5;42m'
      elif ((i == cursor)); then
        color=$'\033[38;5;63m'
      fi
      printf '\033[2K%s%s%s %-10s %-16s %-18s %s%s\n' "$ptr" "$color" "$box" "$line" "$cur" "$next" "$mode_lbl" "$reset" >&2
    done
    if [[ -n "$status_msg" ]]; then
      printf '\033[2K\033[38;5;203m  %s\033[0m\n' "$status_msg" >&2
    else
      printf '\033[2K\n' >&2
    fi
    printf '\033[2K\033[2m  space select • ←→ patch/minor/major • e edit • = align all • enter confirm\033[0m\n' >&2
    printf '\033[2K\033[2m  p/m/M batch patch/minor/major • a toggle all • esc cancel\033[0m\n' >&2
    rendered=1
  }

  local restore_cursor='printf "\033[?25h" >&2'
  trap "$restore_cursor" EXIT
  trap "$restore_cursor; exit 130" INT TERM
  printf '\033[?25l' >&2
  draw_table

  while true; do
    IFS= read -rsn1 key || { eval "$restore_cursor"; trap - INT TERM; return 1; }
    status_msg=""
    case "$key" in
      " "|$'\t')
        ROW_SELECTED[$cursor]=$((1 - ROW_SELECTED[$cursor]))
        ;;
      "")
        local any=0 err=""
        for ((i = 0; i < count; i++)); do
          if ((ROW_SELECTED[i] == 1)); then
            any=1
            local t="${RELEASE_LINES[$i]}-v$(row_next_ver "$i")"
            if tag_exists "$t"; then
              err="Tag '$t' already exists — press 'e' to pick another version."
              break
            fi
          fi
        done
        if [[ -n "$err" ]]; then
          status_msg="$err"
        elif ((any == 0)); then
          status_msg="Select at least one line with Space (or Esc to cancel)."
        else
          break
        fi
        ;;
      k|K)
        cursor=$(((cursor - 1 + count) % count))
        ;;
      j|J)
        cursor=$(((cursor + 1) % count))
        ;;
      h)
        cycle_mode "$cursor" -1
        ;;
      l)
        cycle_mode "$cursor" 1
        ;;
      p)
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && ROW_MODE[$i]="patch"
        done
        ;;
      m)
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && ROW_MODE[$i]="minor"
        done
        ;;
      M)
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && ROW_MODE[$i]="major"
        done
        ;;
      a|A)
        local all_on=1
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 0)) && all_on=0 && break
        done
        local target=$((1 - all_on))
        for ((i = 0; i < count; i++)); do
          ROW_SELECTED[$i]=$target
        done
        ;;
      e|E)
        eval "$restore_cursor"
        local cur_line="${RELEASE_LINES[$cursor]}"
        local cur_val
        cur_val="$(row_next_ver "$cursor")"
        local raw=""
        if raw="$(gum input --header "Custom version for ${cur_line} (X.Y.Z):" --prompt "${cur_line}-v" --placeholder "$cur_val" --value "$cur_val")"; then
          local ver="${raw#"${cur_line}-"}"
          ver="${ver#v}"
          if [[ ! "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            status_msg="Invalid version '$raw' (expected X.Y.Z)."
          elif tag_exists "${cur_line}-v${ver}"; then
            status_msg="Tag '${cur_line}-v${ver}' already exists."
          else
            ROW_SELECTED[$cursor]=1
            ROW_MODE[$cursor]="custom"
            ROW_CUSTOM[$cursor]="$ver"
          fi
        fi
        printf '\033[?25l' >&2
        rendered=0
        ;;
      "=")
        local any_sel=0
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && any_sel=1 && break
        done
        if ((any_sel == 0)); then
          status_msg="Select at least one line first before aligning versions."
        else
          eval "$restore_cursor"
          local seed
          seed="$(row_next_ver "$cursor")"
          local raw=""
          if raw="$(gum input --header "Align all selected lines to version (X.Y.Z):" --prompt "v" --placeholder "$seed" --value "$seed")"; then
            local ver="${raw#v}"
            if [[ ! "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
              status_msg="Invalid version '$raw' (expected X.Y.Z)."
            else
              local clash=""
              for ((i = 0; i < count; i++)); do
                if ((ROW_SELECTED[i] == 1)) && tag_exists "${RELEASE_LINES[$i]}-v${ver}"; then
                  clash="${RELEASE_LINES[$i]}-v${ver}"
                  break
                fi
              done
              if [[ -n "$clash" ]]; then
                status_msg="Tag '$clash' already exists."
              else
                for ((i = 0; i < count; i++)); do
                  if ((ROW_SELECTED[i] == 1)); then
                    ROW_MODE[$i]="custom"
                    ROW_CUSTOM[$i]="$ver"
                  fi
                done
              fi
            fi
          fi
          printf '\033[?25l' >&2
          rendered=0
        fi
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
            "[D") cycle_mode "$cursor" -1 ;;
            "[C") cycle_mode "$cursor" 1 ;;
          esac
        else
          eval "$restore_cursor"
          trap - INT TERM
          return 1
        fi
        ;;
    esac
    draw_table
  done

  eval "$restore_cursor"
  trap - INT TERM
  return 0
}

echo ""
if ! run_release_table; then
  exit 0
fi

PLANNED_TAGS=()
PLANNED_PREVS=()
for i in "${!RELEASE_LINES[@]}"; do
  if ((ROW_SELECTED[i] == 1)); then
    PLANNED_TAGS+=("${RELEASE_LINES[$i]}-v$(row_next_ver "$i")")
    PLANNED_PREVS+=("${PREV_TAGS[$i]}")
  fi
done

echo ""
ui_header "Release Summary"
printf 'Target: origin/main (%s) %s\n\n' "$TARGET_SHA" "$TARGET_SUBJECT"

OLDEST_PREV=""
for i in "${!PLANNED_TAGS[@]}"; do
  tag="${PLANNED_TAGS[$i]}"
  prev="${PLANNED_PREVS[$i]}"
  if [[ -n "$prev" ]]; then
    printf '  \033[1;38;5;63m%-18s\033[0m (previous: %s)\n' "$tag" "$prev"
    if [[ -z "$OLDEST_PREV" ]] || git -C "$ROOT_DIR" merge-base --is-ancestor "$prev" "$OLDEST_PREV" 2>/dev/null; then
      OLDEST_PREV="$prev"
    fi
  else
    printf '  \033[1;38;5;63m%-18s\033[0m (first release)\n' "$tag"
  fi
done

echo ""
if [[ -n "$OLDEST_PREV" ]]; then
  total="$(git -C "$ROOT_DIR" rev-list --count "${OLDEST_PREV}..origin/main")"
  printf 'Changes since %s (%s commit(s)):\n' "$OLDEST_PREV" "$total"
  if [[ "$total" -eq 0 ]]; then
    printf '  (no new commits)\n'
  else
    git -C "$ROOT_DIR" log --oneline -n "$MAX_COMMITS" "${OLDEST_PREV}..origin/main" | sed 's/^/  /'
    if [[ "$total" -gt "$MAX_COMMITS" ]]; then
      printf '  ... and %d more commit(s)\n' $((total - MAX_COMMITS))
    fi
  fi
else
  printf 'Recent commits on origin/main:\n'
  git -C "$ROOT_DIR" log --oneline -n "$MAX_COMMITS" origin/main | sed 's/^/  /'
fi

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
