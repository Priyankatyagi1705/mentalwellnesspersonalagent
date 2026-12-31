#!/bin/bash
# Puts the agent on its Sprite: copies the code, runs it as the "http" service, opens the URL, sets the daily automation.
# Safe to run again. Needs flyctl, signed in. Writes the URL and app key for the iOS app without printing the key.
set -euo pipefail
export FLY_NO_PROMPT=1
FLY=${FLY:-$(command -v fly || echo "$HOME/.fly/bin/fly")}
ORG=${ORG:-priyanka-tyagi} SPRITE=${SPRITE:-companion}
HERE=$(cd "$(dirname "$0")" && pwd)
SECRETS="$HERE/../ios/Companion/App/Secrets.local.json"
HOME_DIR=/home/sprite/companion
in_sprite() { "$FLY" sprites exec -o "$ORG" -s "$SPRITE" --no-port-forward --no-stdin -- "$@"; }

EXISTING=$("$FLY" sprites list -o "$ORG")   # a failure here stops the script rather than creating anything
grep -qx "$SPRITE" <<<"$EXISTING" || "$FLY" sprites create -o "$ORG" "$SPRITE" --skip-console --max-cpus 2 --max-ram-gb 2

echo "Copying the code"
in_sprite sh -c "rm -rf $HOME_DIR/agent && mkdir -p $HOME_DIR/agent/src $HOME_DIR/agent/public"
"$FLY" sprites file push -o "$ORG" -s "$SPRITE" -p -r "$HERE/src" "$HOME_DIR/agent/src" >/dev/null
"$FLY" sprites file push -o "$ORG" -s "$SPRITE" -p -r "$HERE/public" "$HOME_DIR/agent/public" >/dev/null
"$FLY" sprites file push -o "$ORG" -s "$SPRITE" "$HERE/package.json" "$HOME_DIR/agent/package.json" >/dev/null

echo "Starting the service"
NODE=$(in_sprite sh -c 'node -p process.execPath' | tr -d '\r\n')
"$FLY" sprites services register -o "$ORG" "$SPRITE" http --port 8080 --protocol http --restart always \
  --cwd "$HOME_DIR/agent" --description "Companion agent: HTTP, JSON and NDJSON" \
  ${COMPANION_MODEL:+--env COMPANION_MODEL="$COMPANION_MODEL"} ${WORKOS_CLIENT_ID:+--env WORKOS_CLIENT_ID="$WORKOS_CLIENT_ID"} \
  -- "$NODE" --disable-warning=ExperimentalWarning src/server.mjs >/dev/null
"$FLY" sprites services restart -o "$ORG" "$SPRITE" http >/dev/null || true
"$FLY" sprites config update -o "$ORG" "$SPRITE" --url-auth public >/dev/null   # the app checks its own key on every /v1 call

echo "Setting the daily automation"
"$FLY" sprites automations get -o "$ORG" "$SPRITE" prepare-evenings >/dev/null 2>&1 ||
  "$FLY" sprites automations create -o "$ORG" "$SPRITE" prepare-evenings --cron '0 14 * * *' --timezone America/Los_Angeles \
    --exec --after sleep_if_woken --timeout 10m -- "$NODE" --disable-warning=ExperimentalWarning "$HOME_DIR/agent/src/prepare.mjs" >/dev/null

URL=$("$FLY" sprites url -o "$ORG" "$SPRITE" --json | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const f=o=>typeof o==="string"?(/^https:/.test(o)?o:null):o&&typeof o==="object"?Object.values(o).map(f).find(Boolean):null;console.log(f(JSON.parse(s)).replace(/\/$/,""))})')
for _ in $(seq 20); do curl -fsS -m 10 "$URL/healthz" >/dev/null 2>&1 && break; sleep 1; done
umask 077
KEY=$(in_sprite cat /home/sprite/companion-data/app-key | tr -d '\r\n') URL="$URL" node -e 'require("fs").writeFileSync(process.argv[1], JSON.stringify({ baseURL: process.env.URL, key: process.env.KEY }) + "\n", { mode: 0o600 })' "$SECRETS"
echo "Live at $URL"
curl -fsS "$URL/healthz"; echo
echo "Watch it think (private link, for your own screen):"
SECRETS="$SECRETS" node -e 'const s=JSON.parse(require("fs").readFileSync(process.env.SECRETS));const k=require("crypto").createHmac("sha256",s.key).update("live page").digest("base64url").slice(0,24);console.log(s.baseURL+"/live#"+k)'
