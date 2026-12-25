#!/bin/sh
# Dead-code scan with outskirts (maintained fork of Periphery).
# Uses the index store produced by the xcodebuild build/test already run in this workspace.
set -eu
cd "$(dirname "$0")/.."

OUTSKIRTS=""
if command -v outskirts >/dev/null 2>&1; then
  OUTSKIRTS="$(command -v outskirts)"
elif [ -x "$HOME/.local/bin/outskirts" ]; then
  OUTSKIRTS="$HOME/.local/bin/outskirts"
fi
if [ -z "$OUTSKIRTS" ]; then
  echo "dead-code: outskirts missing. Install: brew install tiny-earth-moon/tap/outskirts (or download the pinned release)"
  exit 2
fi

INDEX_STORE=".build/Index.noindex/DataStore"
if [ "${1:-}" = "--skip-build" ] && [ -d "$INDEX_STORE" ]; then
  "$OUTSKIRTS" scan --skip-build --index-store-path "$INDEX_STORE" --strict --format xcode
else
  "$OUTSKIRTS" scan --strict --format xcode
fi
echo "dead-code: OK"
