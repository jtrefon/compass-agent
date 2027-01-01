#!/bin/sh
# Operator-driven hardware trial. Start only from the visible test host.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
marker=.build/run-live-route
(set -C; : > "$marker")
trap 'rm -f "$marker"' EXIT
echo 'Activate Compass Agent and select Start within 90 seconds. Escape ends the trial.'
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent -configuration Release \
    -derivedDataPath .build -destination 'platform=macOS,arch=arm64' ENABLE_TESTABILITY=YES \
    '-only-testing:CompassAgentTests/LiveRouteTrial/foregroundConversation()' test
