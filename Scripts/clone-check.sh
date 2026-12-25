#!/bin/sh
# Copy-paste / structural clone detection with PMD CPD (Swift grammar).
# Thresholds are policy: see docs/ANTI_SLOP.md.
set -eu
cd "$(dirname "$0")/.."

command -v pmd >/dev/null || { echo "clone-check: pmd missing (brew install pmd)"; exit 2; }

fail=0

# Sources: 40 normalized tokens catches duplicated logic with renamed identifiers/literals.
if ! pmd cpd --language swift --minimum-tokens 40 \
  --ignore-identifiers --ignore-literals --fail-on-violation \
  --format text -d Sources; then
  echo "clone-check: duplicate code found in Sources (threshold: 40 tokens)"
  fail=1
fi

# Tests: stricter token floor to allow similar fixture setup, still catches copy-paste test walls.
if ! pmd cpd --language swift --minimum-tokens 80 \
  --ignore-literals --fail-on-violation \
  --format text -d Tests; then
  echo "clone-check: duplicate code found in Tests (threshold: 80 tokens)"
  fail=1
fi

if [ "$fail" -ne 0 ]; then
  echo "clone-check: FAILED"
  exit 1
fi
echo "clone-check: OK"
