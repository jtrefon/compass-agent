#!/bin/sh
# Apply the ordinary Release benchmark to the verified experimental head.
set -eu
cd "$(dirname "$0")/.."
[ "$#" -eq 1 ] || { echo "usage: ./Scripts/mtp-benchmark.sh HEAD_DIRECTORY" >&2; exit 2; }
revision=$(git rev-parse HEAD)
[ -z "$(git status --porcelain)" ] || exit 1
mkdir -p .build
work=$(mktemp -d .build/mtp-benchmark.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
python3 Scripts/mtp_review.py "$1" "$work/head"
marker=.build/run-mtp-benchmark
(set -C; printf '%s' "$work/head" > "$marker")
trap 'rm -f "$marker"; rm -rf "$work"' EXIT
(set -C; printf '%s' "$revision" > .build/run-benchmark)
trap 'rm -f "$marker" .build/run-benchmark; rm -rf "$work"' EXIT
rm -f .build/mtp-benchmark.json
log=.build/mtp-benchmark.log
xcodebuild -project compass-agent.xcodeproj -scheme compass-agent -configuration Release \
    -derivedDataPath .build -destination 'platform=macOS,arch=arm64' \
    -only-testing:CompassAgentTests/LocalBenchmarkTests ENABLE_TESTABILITY=YES test > "$log" 2>&1 || {
    tail -40 "$log"
    exit 1
}
grep -F '[benchmark]' "$log"
./Scripts/runtime-check.sh Release "$log"
[ -z "$(git status --porcelain)" ] && [ "$revision" = "$(git rev-parse HEAD)" ] || exit 1
python3 Scripts/benchmark_check.py --results .build/mtp-benchmark.json --baseline BENCHMARKS.md
