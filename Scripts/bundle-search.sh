#!/bin/sh
# Stage Homebrew inputs only at build time. Never modify the originals.
set -eu
contents="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
rg="$contents/MacOS/rg"
lib="$contents/Frameworks/libpcre2-8.0.dylib"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Resources"
install -m 755 /opt/homebrew/opt/ripgrep/bin/rg "$rg"
install -m 755 /opt/homebrew/opt/pcre2/lib/libpcre2-8.0.dylib "$lib"
install -m 644 /opt/homebrew/opt/ripgrep/LICENSE-MIT "$contents/Resources/ripgrep-LICENSE.txt"
install -m 644 /opt/homebrew/opt/pcre2/LICENCE.md "$contents/Resources/PCRE2-LICENSE.txt"
install_name_tool -id @rpath/libpcre2-8.0.dylib "$lib"
install_name_tool -change /opt/homebrew/opt/pcre2/lib/libpcre2-8.0.dylib @executable_path/../Frameworks/libpcre2-8.0.dylib "$rg"
for file in "$lib" "$rg"; do
  codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --timestamp=none "$file"
done
