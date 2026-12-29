#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
touch .build/run-profile
trap 'rm -f .build/run-profile' EXIT
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent -configuration Release \
    -derivedDataPath .build -destination 'platform=macOS,arch=arm64' \
    -only-testing:CompassAgentTests/ResponseProfileTests ENABLE_TESTABILITY=YES test
