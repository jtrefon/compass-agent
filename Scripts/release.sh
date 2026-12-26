#!/bin/sh
# Cut a release: preflight -> bump -> changelog/context -> commit -> tag -> push.
# Usage: ./Scripts/release.sh <major|minor|patch>
# The tag push triggers .github/workflows/release.yml which publishes the GitHub Release.
set -eu
cd "$(dirname "$0")/.."

PART="${1:-}"
case "$PART" in
  major|minor|patch) ;;
  *) echo "usage: ./Scripts/release.sh <major|minor|patch>"; exit 2 ;;
esac

if [ -n "$(git status --porcelain)" ]; then
  echo "release: working tree is not clean; commit or stash first"
  exit 1
fi

echo "== full preflight =="
./Scripts/preflight.sh

echo "== benchmark regression gate (SPEC-023-AC3) =="
./Scripts/benchmark.sh --check

echo "== bump version =="
./Scripts/version.sh bump "$PART"
NEW="$(./Scripts/version.sh show)"
echo "release: new version $NEW"
echo "release: edit CHANGELOG.md section [$NEW] with the release notes, then press Enter to continue (Ctrl-C to abort)"
read -r _
./Scripts/context-pack.sh --write
./Scripts/version.sh check

git add -A
git commit -m "chore(release): v$NEW"
git tag -a "v$NEW" -m "Compass Agent v$NEW"
git push origin main
git push origin "v$NEW"
echo "release: pushed v$NEW — watch the Release workflow: gh run watch"
