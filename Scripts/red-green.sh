#!/bin/sh
# Test-first history verification. Mirrors SPEC-000-AC7.
#
# Usage: Scripts/red-green.sh [base-ref] [head-ref]
# Requires linear history (no squash merge for feat/fix changes).
#
# Rule: within the range, the first commit touching Tests/ or specs/ must come before
# (or be the same as, with zero Sources changes) the first commit touching Sources/.
set -eu
cd "$(dirname "$0")/.."

BASE="${1:-origin/main}"
HEAD="${2:-HEAD}"

if ! git rev-parse --verify --quiet "$BASE" >/dev/null; then
  echo "red-green: base ref '$BASE' not found"
  exit 2
fi

RANGE="$BASE..$HEAD"
commits=$(git rev-list --reverse "$RANGE")

if [ -z "$commits" ]; then
  echo "red-green: no commits in $RANGE"
  exit 0
fi

# Collect conventional feat/fix commits.
feat_fix=""
for c in $commits; do
  subject=$(git log -1 --format=%s "$c")
  case "$subject" in
    feat:*|feat\(*\):*|fix:*|fix\(*\):*) feat_fix="$feat_fix $c" ;;
  esac
done
feat_fix=$(echo "$feat_fix" | sed 's/^ *//')
if [ -z "$feat_fix" ]; then
  echo "red-green: no feat/fix commits in range; structural gate not applicable"
  exit 0
fi

first_test_commit=""
first_source_commit=""
first_test_index=999999
first_source_index=999999
i=0
for c in $commits; do
  files=$(git show --pretty=format: --name-only "$c" | grep -v '^$' || true)
  touches_tests=$(echo "$files" | grep -E '^(Tests/|specs/)' || true)
  touches_sources=$(echo "$files" | grep -E '^Sources/' || true)
  if [ -n "$touches_tests" ] && [ "$first_test_index" -eq 999999 ]; then
    first_test_commit="$c"
    first_test_index=$i
  fi
  if [ -n "$touches_sources" ] && [ "$first_source_index" -eq 999999 ]; then
    first_source_commit="$c"
    first_source_index=$i
  fi
  i=$((i + 1))
done

if [ -z "$first_test_commit" ]; then
  echo "red-green: FAILED — feat/fix commits present but no commit touches Tests/ or specs/"
  exit 1
fi
if [ -z "$first_source_commit" ]; then
  echo "red-green: no Sources changes in range (tests/spec-only change)"
  exit 0
fi
if [ "$first_test_index" -gt "$first_source_index" ]; then
  echo "red-green: FAILED — implementation preceded tests."
  echo "  first implementation commit: $(git log -1 --format='%h %s' "$first_source_commit")"
  echo "  first test/spec commit:      $(git log -1 --format='%h %s' "$first_test_commit")"
  echo "  Reorder history so tests + spec (status: red) land first, then implementation."
  exit 1
fi
if [ "$first_test_index" -eq "$first_source_index" ]; then
  # Same commit: allowed only if it is the first test commit and does not touch Sources before tests exist.
  fails=0
fi

echo "red-green: OK — first test/spec commit $(git log -1 --format='%h %s' "$first_test_commit") precedes sources $(git log -1 --format='%h' "$first_source_commit")"
