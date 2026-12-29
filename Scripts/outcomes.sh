#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
touch .build/run-outcomes
trap 'rm -f .build/run-outcomes' EXIT
./Scripts/test.sh -enableCodeCoverage YES -only-testing:CompassAgentTests/OutcomeTests
