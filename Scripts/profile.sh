#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/profile.XXXXXXXX)
trap 'rm -f .build/run-profile; rm -rf "$work"' EXIT
output=.build/response-profile.json
if [ "$#" -gt 0 ]; then
    [ "$#" -eq 1 ] || exit 2
    python3 Scripts/mtp_review.py "$1" "$work/head"
    output=.build/mtp-profile.json
    printf '%s' "$work/head" > .build/run-profile
else
    : > .build/run-profile
fi
rm -f "$output"
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent -configuration Release \
    -derivedDataPath .build -destination 'platform=macOS,arch=arm64' \
    -only-testing:CompassAgentTests/ResponseProfileTests ENABLE_TESTABILITY=YES test
if [ "$#" -eq 1 ]; then
    python3 Scripts/mtp_review.py "$output"
fi
