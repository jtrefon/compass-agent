#!/bin/sh
# Sync labels, milestones, epic issues and spec issues to GitHub from specs/.
# Idempotent. Usage: ./Scripts/sync-issues.sh [--dry-run]
set -eu
cd "$(dirname "$0")/.."
exec python3 Scripts/sync_issues.py "$@"
