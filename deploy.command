#!/bin/bash
# Double-click: puts the agent on your Fly.io Sprite, then points the app at it.
cd "$(dirname "$0")" || exit 1
export PATH="$HOME/.fly/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
LOG="$(mktemp)"
bash server/deploy.sh 2>&1 | tee "$LOG"
URL="$(grep -oE "judges' page: https://[^ ]+" "$LOG" | grep -oE 'https://[^ ]+' | tail -1)"
rm -f "$LOG"
if [ -n "$URL" ]; then echo "EXPO_PUBLIC_AGENT_URL=$URL" > app/.env; echo; echo "The app now talks to $URL. Restart start.command to pick it up."; fi
echo; echo "Press Return to close."; read -r
