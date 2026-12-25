#!/bin/sh
set -eu
CONFIG="${COMPASS_AGENT_CONFIG:-Debug}"
cd "$(dirname "$0")/.."
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent \
  -configuration "$CONFIG" -derivedDataPath .build \
  -destination 'platform=macOS,arch=arm64' build "$@"
