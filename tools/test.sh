#!/bin/sh
# Core checks without Xcode: dates, sample life, chat import, fixtures, notifications, the whole story.
# usage: tools/test.sh [--live | --signals]    (--live also runs the story against the real Sprite)
set -e
R=$(cd "$(dirname "$0")/.." && pwd); O=${COMPANION_TEST_OUT:-$R/build/test}
COMPANION_SOURCES="$(find "$R/ios/Companion/Core" "$R/ios/CompanionTests" -name '*.swift') $R/tools/TestMain.swift" "$R/tools/mac-build.sh" "$O" >&2
exec "$O/Companion" "$@"
