#!/bin/sh
# Gated real-weight smoke test (SPEC-005). Requires the pinned model in
# ~/Library/Application Support/Compass Agent/models (ModelStore default directory).
set -eu
cd "$(dirname "$0")/.."
CONFIG="${COMPASS_CONFIG:-Debug}"
mkdir -p .build
touch .build/run-mlx-smoke
trap 'rm -f .build/run-mlx-smoke' EXIT
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent \
  -configuration "$CONFIG" -derivedDataPath .build \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:CompassAgentTests/MLXProviderIntegrationTests test "$@"
