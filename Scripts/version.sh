#!/bin/sh
# Version helper. Usage: version.sh [show|check|bump <major|minor|patch|X.Y.Z>]
set -eu
cd "$(dirname "$0")/.."
exec python3 Scripts/version.py "$@"
