#!/bin/sh
# Local gate runner. Mirrors CI (SPEC-000-AC9).
#   ./Scripts/preflight.sh         full: fast gates + build + coverage + dead code
#   ./Scripts/preflight.sh --fast  fast gates only (pre-commit)
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"

MODE="${1:-full}"

echo "== guardrails =="
./Scripts/guardrails.sh
echo "== lint =="
./Scripts/lint.sh
echo "== spec check =="
./Scripts/spec-check.sh --check
echo "== context pack =="
./Scripts/context-pack.sh --check
echo "== version =="
./Scripts/version.sh check
echo "== deps & secrets =="
./Scripts/deps-check.sh
echo "== clone check =="
./Scripts/clone-check.sh

if [ "$MODE" = "--fast" ]; then
  echo "preflight(fast): OK"
  exit 0
fi

echo "== benchmark gate fixtures =="
python3 Tests/benchmark_gate_test.py
python3 Tests/mtp_gate_test.py
echo "== build =="
./Scripts/build.sh

echo "== tests + coverage =="
./Scripts/coverage.sh

echo "== dead code =="
./Scripts/dead-code.sh --skip-build

echo "preflight: OK"
