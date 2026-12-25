#!/bin/sh
# Static style and quality lint: SwiftLint strict + SwiftFormat lint.
set -eu
cd "$(dirname "$0")/.."

command -v swiftlint >/dev/null || { echo "lint: swiftlint missing (brew install swiftlint)"; exit 2; }
command -v swiftformat >/dev/null || { echo "lint: swiftformat missing (brew install swiftformat)"; exit 2; }

swiftlint lint --strict --quiet
swiftformat . --lint --quiet
echo "lint: OK"
