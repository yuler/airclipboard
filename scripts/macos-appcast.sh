#!/usr/bin/env bash
# Generates the Sparkle appcast (with binary deltas) for a freshly built desktop release.
# Run after scripts/macos-release.sh (the DMG must already be notarized + stapled) and before
# publishing the GitHub Release. Writes into the release dir:
#   appcast.xml, *.delta, RELEASE_NOTES.md (the GitHub Release body for this tag).
# The appcast lists this release plus the previous PREV_COUNT desktop releases, and the newest
# item's notes concatenate all of them, so an upgrade from any listed version shows every
# change in between. Deltas go from each previous DMG to this one. Download URLs point at each
# version's own release; deltas live on this one. scripts/pages-latest-json.sh serves the
# published appcast at https://airclipboard.yuler.dev/releases/desktop/appcast.xml.
# Env: TAG (desktop-vX.Y.Z, required), SPARKLE_EDDSA_PRIVATE_KEY (required),
#      REPO (default yuler/airclipboard), OUT (default macos/.build/release),
#      DD (macos-release.sh derived data, holds Sparkle's tools), PREV_COUNT (default 3).
# Needs gh (GH_TOKEN) and jq.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${OUT:-$ROOT/macos/.build/release}
DD=${DD:-$ROOT/macos/.build/release-dd}
REPO=${REPO:-yuler/airclipboard}
PREV_COUNT=${PREV_COUNT:-3}
TAG=${TAG:?TAG is required (desktop-vX.Y.Z)}
: "${SPARKLE_EDDSA_PRIVATE_KEY:?SPARKLE_EDDSA_PRIVATE_KEY is required}"
V=${TAG#desktop-v}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*" >&2; }

GEN=$(find "$DD/SourcePackages/artifacts" -type f -name generate_appcast -perm -111 2>/dev/null | head -n 1)
[[ -n $GEN ]] || die "generate_appcast not found under $DD (run macos-release.sh first)"
[[ -f $OUT/AirClipboard-$V.dmg ]] || die "$OUT/AirClipboard-$V.dmg not found"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/airclipboard-appcast.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
ARCH=$WORK/archives
mkdir -p "$ARCH"
cp "$OUT/AirClipboard-$V.dmg" "$ARCH/"

# ── Previous releases: DMG (delta base) + notes ───────────────────────────────
prev_tags=$(gh api --paginate "repos/$REPO/releases?per_page=100" | jq -rs --arg cur "$TAG" '
  add // [] | map(select((.draft | not) and (.prerelease | not)
    and (.tag_name | test("^desktop-v[0-9]+\\.[0-9]+\\.[0-9]+$")) and .tag_name != $cur))
  | .[].tag_name' | sort -V | tail -n "$PREV_COUNT")

versions=()
for t in $prev_tags; do
  v=${t#desktop-v}
  if gh release download "$t" --repo "$REPO" --pattern "AirClipboard-$v.dmg" --dir "$ARCH" 2>/dev/null; then
    gh release view "$t" --repo "$REPO" --json body --jq .body >"$WORK/notes-$v.md"
    versions+=("$v")
  else
    log "skip $t: no AirClipboard-$v.dmg asset"
  fi
done

# ── Notes: this release's body, then cumulative notes per appcast item ────────
prev_tag=$(printf '%s\n' $prev_tags | tail -n 1)
gh api -X POST "repos/$REPO/releases/generate-notes" -f tag_name="$TAG" \
  ${prev_tag:+-f previous_tag_name="$prev_tag"} --jq .body >"$WORK/notes-$V.md"
cp "$WORK/notes-$V.md" "$OUT/RELEASE_NOTES.md"
versions+=("$V")

# Item for version i = its own notes followed by every older version's, newest first.
for ((i = 0; i < ${#versions[@]}; i++)); do
  : >"$ARCH/AirClipboard-${versions[i]}.md"
  for ((j = i; j >= 0; j--)); do
    {
      printf '## %s\n\n' "${versions[j]}"
      cat "$WORK/notes-${versions[j]}.md"
      printf '\n\n'
    } >>"$ARCH/AirClipboard-${versions[i]}.md"
  done
done

# ── Appcast + deltas ──────────────────────────────────────────────────────────
log "generate_appcast for ${versions[*]}"
placeholder=https://appcast.invalid
printf '%s' "$SPARKLE_EDDSA_PRIVATE_KEY" | "$GEN" --ed-key-file - \
  --download-url-prefix "$placeholder/" --embed-release-notes \
  --full-release-notes-url "https://github.com/$REPO/releases?q=desktop-v" \
  --maximum-versions $((PREV_COUNT + 1)) --maximum-deltas "$PREV_COUNT" "$ARCH"

# DMGs sit on their own release; the delta files are uploaded with this one.
base=https://github.com/$REPO/releases/download
sed -E \
  -e "s#$placeholder/(AirClipboard-([0-9]+\\.[0-9]+\\.[0-9]+)\\.dmg)#$base/desktop-v\\2/\\1#g" \
  -e "s#$placeholder/#$base/$TAG/#g" \
  "$ARCH/appcast.xml" >"$OUT/appcast.xml"
! grep -q "appcast.invalid" "$OUT/appcast.xml" || die "unrewritten URL left in appcast.xml"
find "$ARCH" -maxdepth 1 -name '*.delta' -exec cp {} "$OUT/" \;
log "Done: $OUT/appcast.xml ($(find "$OUT" -maxdepth 1 -name '*.delta' | wc -l | tr -d ' ') deltas)"
