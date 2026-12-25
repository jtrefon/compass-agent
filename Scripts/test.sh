#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./Scripts/check-invariants.sh
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent \
  -configuration Debug -derivedDataPath .build \
  -destination 'platform=macOS,arch=arm64' test "$@"
