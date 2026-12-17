#!/usr/bin/env bash
# Writes <out>/<line>/latest.json for each release line from the newest published
# (non-draft, non-prerelease) GitHub Release whose tag is <line>-vX.Y.Z.
# desktop also gets appcast.xml (Sparkle feed) copied from that release's asset.
# Lines with no release yet get no file. Called by .github/workflows/pages.yml.
# Usage: pages-latest-json.sh [out-dir]   (default: website/public/releases)
# Env: REPO (default: yuler/airclipboard); needs gh (GH_TOKEN) and jq.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$ROOT/website/public/releases}
REPO=${REPO:-yuler/airclipboard}
LINES=(desktop cli relay ios android)

releases=$(gh api --paginate "repos/$REPO/releases?per_page=100" | jq -s 'add // []')

for line in "${LINES[@]}"; do
  json=$(jq --arg line "$line" '
    def asset(re): (map(select(.name | test(re))) | first | .browser_download_url) // null;
    def assets_for($l):
      if $l == "desktop" then {
        "macos-dmg":  asset("^AirClipboard-.*\\.dmg$"),
        "sha256sums": asset("^SHA256SUMS$")
      }
      elif $l == "cli" then {
        "linux-amd64":  asset("-linux-amd64$"),
        "linux-arm64":  asset("-linux-arm64$"),
        "darwin-amd64": asset("-darwin-amd64$"),
        "darwin-arm64": asset("-darwin-arm64$"),
        "sha256sums":   asset("^SHA256SUMS$")
      }
      elif $l == "android" then { "apk": asset("\\.apk$") }
      else {} end;
    map(select(.draft | not) | select(.prerelease | not)
        | select(.tag_name | test("^" + $line + "-v[0-9]+\\.[0-9]+\\.[0-9]+")))
    | sort_by(.published_at) | last
    | if . == null then empty else {
        version: (.tag_name | ltrimstr($line + "-v")),
        tag: .tag_name,
        published_at: .published_at,
        url: .html_url,
        assets: (.assets | assets_for($line))
      } end
  ' <<<"$releases")
  if [[ -z $json ]]; then
    echo "$line: no release" >&2
    continue
  fi
  mkdir -p "$OUT/$line"
  printf '%s\n' "$json" >"$OUT/$line/latest.json"
  echo "$line: $(jq -r .tag <<<"$json") -> $OUT/$line/latest.json" >&2
  # The desktop release also carries the Sparkle appcast (SUFeedURL points at the Pages copy).
  if [[ $line == desktop ]]; then
    gh release download "$(jq -r .tag <<<"$json")" --repo "$REPO" --pattern appcast.xml \
      --output "$OUT/$line/appcast.xml" --clobber 2>/dev/null || echo "$line: no appcast.xml asset" >&2
  fi
done
