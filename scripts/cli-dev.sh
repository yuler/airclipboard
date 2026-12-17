#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR/cli"

if [[ "$(uname -s)" == "Linux" ]]; then
  go generate ./internal/omarchy
fi

if [[ "$#" -eq 0 ]]; then
  exec go run ./cmd/airclipboard daemon
else
  exec go run ./cmd/airclipboard "$@"
fi
