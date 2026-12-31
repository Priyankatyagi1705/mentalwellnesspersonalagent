#!/bin/sh
# Build, install and start on an iPhone simulator. Needs Xcode.
# usage: tools/run-ios.sh ["simulator name"] [launch arguments...]
#   e.g. tools/run-ios.sh "iPhone 17 Pro" -autoplay -pace 1.2
set -e
R=$(cd "$(dirname "$0")/.." && pwd); O=${COMPANION_IOS_OUT:-$R/build/ios}
[ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
case "$1" in ""|-*) D=$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1);; *) D=$1; shift;; esac
[ -n "$D" ] || { echo "no iPhone simulator found. In Xcode: Settings, Components, add an iOS runtime."; exit 1; }
xcrun simctl bootstatus "$D" -b >/dev/null
xcodebuild -project "$R/ios/Companion.xcodeproj" -scheme Companion -configuration Debug -destination "platform=iOS Simulator,name=$D" -derivedDataPath "$O" -quiet build
xcrun simctl install "$D" "$O/Build/Products/Debug-iphonesimulator/Companion.app"
xcrun simctl launch --terminate-running-process "$D" com.companion.hackmas "$@"
open -a Simulator
