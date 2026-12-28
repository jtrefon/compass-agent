#!/bin/sh
set -eu
contents=".build/Build/Products/${1:?configuration}/Compass Agent.app/Contents"
failed=0
if grep -Eq 'Class .*MLX.* is implemented in both' "${2:?test log}"; then
  echo "runtime: duplicate MLX classes"
  failed=1
fi
helper="$contents/MacOS/rg"
lib="$contents/Frameworks/libpcre2-8.0.dylib"
for binary in "$helper" "$lib"; do
  test -x "$binary" || { echo "runtime: missing $binary"; exit 1; }
  codesign --verify --strict "$binary"
  if otool -L "$binary" | grep -Eq '^[[:space:]]+/(opt|Users|usr/local)/'; then
    echo "runtime: external dependency in $binary"
    exit 1
  fi
done
test -s "$contents/Resources/ripgrep-LICENSE.txt"
test -s "$contents/Resources/PCRE2-LICENSE.txt"
env -i "$helper" --version | head -1
env -i "$helper" --pcre2-version
exit "$failed"
