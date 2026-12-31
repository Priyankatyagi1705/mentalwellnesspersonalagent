#!/bin/sh
# Picture of one screen with sample state, 402x874 at 2x. No Xcode needed.
# usage: tools/shot.sh <stage> <out.png> [--t seconds] [--clock seconds] [-now ISO]
# --t is how long to wait; --clock freezes the scenery at one moment, for repeatable pictures.
# Rebuilds only when a Swift file changed. Set COMPANION_OUT to your own build folder.
set -e
R=$(cd "$(dirname "$0")/.." && pwd); O=${COMPANION_OUT:-$R/build/shot}
if [ ! -x "$O/Companion" ] || [ -n "$(find "$R/ios/Companion" -type f -newer "$O/Companion" | head -1)" ]; then
  "$R/tools/mac-build.sh" "$O" >&2
fi
exec "$O/Companion" --shot "$@"
