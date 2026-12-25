#!/bin/sh
# Backwards-compatible alias for guardrails.sh.
set -eu
exec "$(dirname "$0")/guardrails.sh" "$@"
