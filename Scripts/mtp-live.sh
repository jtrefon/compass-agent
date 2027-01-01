#!/bin/sh
# Real-weight trials only. Stage the verified head without altering the installed checkpoint.
set -eu
cd "$(dirname "$0")/.."
[ "$#" -eq 1 ] || { echo "usage: ./Scripts/mtp-live.sh HEAD_DIRECTORY" >&2; exit 2; }
mkdir -p .build
work=$(mktemp -d .build/mtp-live.XXXXXXXX)
marker=.build/run-live-mtp
trap 'rm -rf "$work"' EXIT
python3 Scripts/mtp_review.py "$1" "$work/head"
(set -C; printf '%s' "$work/head" > "$marker")
trap 'rm -f "$marker"; rm -rf "$work"' EXIT
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent -configuration Release \
    -derivedDataPath .build -destination 'platform=macOS,arch=arm64' \
    -only-testing:CompassAgentTests/LiveMTPTests ENABLE_TESTABILITY=YES test
