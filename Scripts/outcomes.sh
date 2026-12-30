#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
touch .build/run-outcomes
trap 'rm -f .build/run-outcomes' EXIT
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent -configuration Release \
    -derivedDataPath .build -destination 'platform=macOS,arch=arm64' \
    -only-testing:CompassAgentTests/OutcomeTests ENABLE_TESTABILITY=YES test
