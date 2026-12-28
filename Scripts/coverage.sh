#!/bin/sh
# Run tests with code coverage and enforce the coverage ratchet.
# Usage: ./Scripts/coverage.sh [--update-baseline] [--no-run]
set -eu
cd "$(dirname "$0")/.."

UPDATE_BASELINE=0
NO_RUN=0
for arg in "$@"; do
  case "$arg" in
    --update-baseline) UPDATE_BASELINE=1 ;;
    --no-run) NO_RUN=1 ;;
    *) echo "coverage: unknown argument $arg"; exit 2 ;;
  esac
done

if [ "$NO_RUN" -eq 0 ]; then
  rm -rf .build/Test.xcresult .build/coverage-export
  xcodebuild -project compass-agent.xcodeproj -scheme compass-agent \
    -configuration Debug -derivedDataPath .build \
    -destination 'platform=macOS,arch=arm64' \
    -enableCodeCoverage YES -resultBundlePath .build/Test.xcresult \
    test > .build/test.log 2>&1 || {
      echo "coverage: tests failed; first diagnostics and tail of log:"
      grep -Ei 'recorded an issue|fatal error|uncaught exception|signal [0-9]+|crash|assertion failed|unexpected exit|restarting after|error: .*test' .build/test.log \
        | cut -c1-400 | head -40 || true
      tail -40 .build/test.log
      exit 1
    }
  ./Scripts/runtime-check.sh Debug .build/test.log
fi

rm -rf .build/coverage-export
xcrun xcresulttool export coverage \
  --path .build/Test.xcresult \
  --output-path .build/coverage-export >/dev/null

if [ "$UPDATE_BASELINE" -eq 1 ]; then
  python3 Scripts/coverage_report.py --update-baseline
else
  python3 Scripts/coverage_report.py
fi
