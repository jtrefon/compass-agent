#!/bin/sh
# SPEC-028-AC3. Build with coverage.sh first. The runner links the actual app
# and loads the same prompt and Metal resources without the XCTest transport.
set -eu
cd "$(dirname "$0")/.."
products="$PWD/.build/Build/Products/Debug"
app="$products/Compass Agent.app/Contents/MacOS"
packages="$PWD/.build/SourcePackages/checkouts"
temp=$(mktemp -d "$PWD/.build/offline.XXXXXX")
trap 'rm -rf "$temp"' EXIT
runner="$temp/OfflineSmoke"
cp "$app/../Resources/"*.md "$temp/"
for bundle in "$app/../Resources/"*.bundle; do ln -s "$bundle" "$temp/"; done
touch "$temp/offline-probe"
xcrun swiftc -parse-as-library -I "$products" -I "$packages/mlx-swift/Source/Cmlx/include" \
  -Xcc "-fmodule-map-file=$packages/swift-numerics/Sources/_NumericsShims/include/module.modulemap" \
  -Xcc "-fmodule-map-file=$packages/mlx-swift/Source/Cmlx/include/module.modulemap" \
  -Xcc "-fmodule-map-file=$packages/mlx-swift-lm/Libraries/MLXCXGrammar/include/module.modulemap" \
  -Xcc "-fmodule-map-file=$PWD/.build/Build/Intermediates.noindex/GeneratedModuleMaps/yyjson.modulemap" \
  -Xlinker -rpath -Xlinker "$app/../Frameworks" -Xlinker -rpath -Xlinker "$app" "$app/Compass Agent.debug.dylib" Scripts/OfflineSmoke.swift -o "$runner"
profile='(version 1)(allow default)(deny network-outbound (remote ip "*:*"))(deny file-read-data (regex #"/offline-probe$"))'
export LLVM_PROFILE_FILE="$temp/%p.profraw"
/usr/bin/sandbox-exec -p "$profile" "$runner" "$temp/offline-probe"
