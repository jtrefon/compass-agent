#!/bin/sh
# Generate or verify docs/CONTEXT.md. Pass --write to regenerate.
set -eu
cd "$(dirname "$0")/.."
exec python3 Scripts/context_pack.py "$@"
