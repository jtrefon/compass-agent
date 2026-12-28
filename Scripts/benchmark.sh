#!/bin/sh
# Release performance benchmark and regression gate (SPEC-023).
#
#   ./Scripts/benchmark.sh          gated real-weight run (Release) -> .build/benchmark-results.json
#   ./Scripts/benchmark.sh --check  compare latest results against the BENCHMARKS.md baseline
#
# Gating mirrors Scripts/mlx-smoke.sh: COMPASS_RUN_BENCHMARKS=1 or the marker
# file .build/run-benchmark. Weight-free suites never invoke this script; real
# weight runs live outside the PR gate (see specs/SPEC-023 notes).
set -eu
cd "$(dirname "$0")/.."

RESULTS=".build/benchmark-results.json"
BASELINE="BENCHMARKS.md"
MARKER=".build/run-benchmark"
TEST_CLASS="CompassAgentTests/LocalBenchmarkTests"
MODEL_DIR="$HOME/Library/Application Support/Compass Agent/models/mlx-community_Qwen3.5-4B-MLX-4bit"
MODE="run"

for arg in "$@"; do
  case "$arg" in
    --check) MODE="check" ;;
    --help | -h) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "benchmark: unknown argument '$arg' (see --help)" >&2; exit 2 ;;
  esac
done

revision=$(git rev-parse HEAD)
require_clean_revision() {
  if [ -n "$(git status --porcelain)" ] || [ "$revision" != "$(git rev-parse HEAD)" ]; then
    echo "benchmark: requires a clean, unchanged revision" >&2
    exit 1
  fi
}
require_clean_revision
if [ "$MODE" = "run" ]; then
  if [ "${COMPASS_RUN_BENCHMARKS:-}" != "1" ] && [ ! -f "$MARKER" ]; then
    echo "benchmark: gated run refused; set COMPASS_RUN_BENCHMARKS=1 or touch $MARKER (SPEC-023-AC1)" >&2
    exit 1
  fi
  if [ ! -d "$MODEL_DIR" ]; then
    echo "benchmark: pinned Qwen3.5-4B weights missing at $MODEL_DIR (SPEC-023-AC1)" >&2
    exit 1
  fi
  if [ ! -f "Tests/LocalBenchmarkTests.swift" ]; then
    echo "benchmark: harness Tests/LocalBenchmarkTests.swift has not landed yet (SPEC-023-AC1)" >&2
    exit 1
  fi
  candidate=".build/benchmark-candidate.json"
  rm -f "$candidate" "$RESULTS"
  printf '%s' "$revision" > "$MARKER"
  trap 'rm -f "$MARKER"' EXIT
  xcodebuild -project compass-agent.xcodeproj -scheme compass-agent \
    -configuration Release -derivedDataPath .build \
    -destination 'platform=macOS,arch=arm64' \
    -only-testing:"$TEST_CLASS" ENABLE_TESTABILITY=YES test >.build/benchmark-test.log 2>&1 || {
      tail -60 .build/benchmark-test.log
      exit 1
    }
  grep -F '[benchmark]' .build/benchmark-test.log
  ./Scripts/runtime-check.sh Release .build/benchmark-test.log
  require_clean_revision
  if [ ! -f "$candidate" ]; then
    echo "benchmark: run produced no $RESULTS (SPEC-023-AC1)" >&2
    exit 1
  fi
  mv "$candidate" "$RESULTS"
  echo "benchmark: metrics recorded at $RESULTS"
  exit 0
fi

# MODE=check — the release regression gate (SPEC-023-AC3).
if [ ! -f "$BASELINE" ]; then
  echo "benchmark: no committed baseline $BASELINE (SPEC-023-AC2)" >&2
  exit 1
fi
if [ ! -f "$RESULTS" ]; then
  echo "benchmark: no results at $RESULTS; run ./Scripts/benchmark.sh first (SPEC-023-AC3)" >&2
  exit 1
fi
exec python3 Scripts/benchmark_check.py --results "$RESULTS" --baseline "$BASELINE"
