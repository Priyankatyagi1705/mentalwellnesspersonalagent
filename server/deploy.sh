#!/bin/bash
# Puts Companion's agent on a Fly.io Sprite. Safe to run again: it updates what is there.
# Usage: ./deploy.sh            asks before making the URL public
#        FLY_ORG=my-org ./deploy.sh     if you have more than one Fly organization
set -eu
NAME="${SPRITE:-companion}"
DIR="/home/sprite/companion-server"
HERE="$(cd "$(dirname "$0")" && pwd)"

say() { printf '\n%s\n' "$1"; }
stop() { printf '\n%s\n' "$1" >&2; exit 1; }
# fly sprites, with the organization added when one was given (bash 3.2 has no safe empty arrays)
sprites() {
  sub="$1"; shift
  if [ -n "${FLY_ORG:-}" ]; then fly sprites "$sub" -o "$FLY_ORG" "$@"; else fly sprites "$sub" "$@"; fi
}

command -v fly >/dev/null 2>&1 || stop "The fly command is missing. Install it with one of these, then run this again:
  brew install flyctl
  curl -L https://fly.io/install.sh | sh"
fly sprites services register --help >/dev/null 2>&1 || stop "Your fly command is too old for Sprites 2. Run: fly version upgrade"

if ! fly auth whoami >/dev/null 2>&1; then say "Opening your browser to sign in to Fly.io."; fly auth login; fi
say "Signed in as $(fly auth whoami)"

LIST="$(sprites list -q --prefix "$NAME")" || stop "Could not list your Sprites. If you have several organizations, run: FLY_ORG=your-org ./deploy.sh"
if printf '%s\n' "$LIST" | grep -qx "$NAME"; then say "Using your Sprite \"$NAME\"."
else say "Making a Sprite called \"$NAME\"."; sprites create "$NAME" --skip-console; fi

say "Copying the agent."
# Local state, tests and logs stay here. The Sprite keeps its own data folder.
COPYFILE_DISABLE=1 tar czf - -C "$HERE" --exclude ./data --exclude ./node_modules --exclude ./test --exclude ./shots . |
  sprites exec -s "$NAME" --stdin -- sh -c "mkdir -p $DIR && tar xzf - -C $DIR"
sprites exec -s "$NAME" --no-stdin -- /bin/sh -lc 'node -e "process.exit(+process.versions.node.split(\".\")[0] >= 22 ? 0 : 1)"' ||
  stop "The Sprite needs Node 22 or newer. Open it with: fly sprites console -s $NAME"

say "Starting it, and keeping it running."
sprites services register -s "$NAME" http --port 8080 --cwd "$DIR" -e PORT=8080 -e "SPRITE_NAME=$NAME" --restart always -- /bin/sh -lc 'exec node server.js'
sprites services restart -s "$NAME" http

URL="$(sprites url -s "$NAME" -j | grep -oE 'https://[^"[:space:]]+' | head -1)"
[ -n "$URL" ] || stop "It is running, but I could not read its URL. Run: fly sprites url -s $NAME"
URL="${URL%/}"

if ! curl -fsS -m 25 "$URL/health" 2>/dev/null | grep -q '"ok":true'; then
  say "The phone needs a public URL. Anyone with this link could then use the agent, see the sky page
with short previews of notes, and add or reset notes:
  $URL"
  printf 'Make it public? [y/N] '
  read -r ANSWER || ANSWER=""
  case "$ANSWER" in
    y|Y|yes|YES) sprites config update -s "$NAME" --url-auth public ;;
    *) say "Left private. To do it later: fly sprites config update -s $NAME --url-auth public"; exit 0 ;;
  esac
fi

say "Checking."
i=0
until HEALTH="$(curl -fsS -m 15 "$URL/health" 2>/dev/null)"; do
  i=$((i + 1)); [ "$i" -lt 12 ] || stop "No answer from $URL yet. See why: fly sprites services logs -s $NAME http"
  sleep 3
done
say "Companion is live.
  Agent and judges' page: $URL
  Health: $HEALTH
Any connector that says false still needs its key and permission for the Sprite \"$NAME\". See README.md.
To make it private again: fly sprites config update -s $NAME --url-auth sprite"
