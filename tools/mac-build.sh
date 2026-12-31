#!/bin/sh
# Compile the SwiftUI app as a small Mac preview (works without Xcode).
# usage: tools/mac-build.sh [outdir]
set -e
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
R=$(cd "$(dirname "$0")/.." && pwd); O=${1:-$R/build/mac}; mkdir -p "$O/cache"
I=/Library/Developer/CommandLineTools/usr/include/swift
: > "$O/empty.modulemap"
printf '{"version":0,"case-sensitive":"false","roots":[{"type":"directory","name":"%s","contents":[{"type":"file","name":"module.modulemap","external-contents":"%s"}]}]}' "$I" "$O/empty.modulemap" > "$O/ov.yaml"
# COMPANION_SOURCES lets tools/test.sh reuse these flags for a smaller set of files.
[ -n "$COMPANION_SOURCES" ] || COMPANION_SOURCES=$(find "$R/ios/Companion" -name '*.swift')
xcrun swiftc -parse-as-library -swift-version 5 -Onone -j 4 -module-name Companion -target arm64-apple-macos14.0 \
  -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk -module-cache-path "$O/cache" \
  -vfsoverlay "$O/ov.yaml" -Xcc -ivfsoverlay -Xcc "$O/ov.yaml" \
  $COMPANION_SOURCES -o "$O/Companion"
# A bare program looks for its resources beside itself.
find "$R/ios/Companion" \( -name '*.ndjson.txt' -o -name '*.local.json' -o -name '*.ttf' -o -name '*.otf' -o -name '*.m4a' -o -name '*.metal' \) -exec cp {} "$O/" \;
echo built "$O/Companion"
