#!/bin/sh
# Bundle real agent transcripts (agent/test/recorded/understand.ndjson, plan.ndjson, talk.ndjson) as the offline recording, then check them.
# The app moves their dates to the coming Sunday by itself.
set -e
R=$(cd "$(dirname "$0")/.." && pwd); F=$R/ios/Companion/App/Fixtures; n=0
for name in understand plan talk; do
  s=$R/agent/test/recorded/$name.ndjson
  [ -s "$s" ] || { echo "no $name.ndjson, keeping the current one"; continue; }
  tail -n 1 "$s" | grep -q '"done"' || { echo "$name.ndjson is cut short, keeping the current one"; continue; }
  cp "$s" "$F/$name.ndjson.txt"; n=$((n + 1)); echo "bundled $name"
done
[ $n -eq 0 ] || "$R/tools/test.sh"
