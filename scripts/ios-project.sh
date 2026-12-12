#!/usr/bin/env bash
# Generate ios/AirClipboard.xcodeproj. APPLE_TEAM_ID comes from the environment or <repo>/.env
# (see .env.example); leave it empty for unsigned simulator builds.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE=${ENV_FILE:-$ROOT/.env}
if [[ -z ${APPLE_TEAM_ID:-} && -f $ENV_FILE ]]; then
  APPLE_TEAM_ID=$(sed -n 's/^APPLE_TEAM_ID=//p' "$ENV_FILE" | tail -1 | tr -d '"'"'"' ')
fi
export APPLE_TEAM_ID=${APPLE_TEAM_ID:-}

cd "$ROOT/ios"
xcodegen generate
