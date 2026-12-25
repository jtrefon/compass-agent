#!/bin/sh
# Spec validation + AC/test traceability. Pass --write to regenerate docs/TRACEABILITY.md.
set -eu
cd "$(dirname "$0")/.."
exec python3 Scripts/spec_check.py "$@"
