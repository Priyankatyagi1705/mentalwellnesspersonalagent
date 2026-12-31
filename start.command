#!/bin/bash
# Double-click to run Companion on your iPhone (Expo Go) from this Mac.
cd "$(dirname "$0")/app" || exit 1
command -v node >/dev/null || { echo "Node isn't installed. Get it from https://nodejs.org, then double-click this again."; read -r; exit 1; }
[ -d node_modules ] || { echo "First run: installing (a minute or two)..."; npm install || { read -r; exit 1; }; }
echo; echo "When the QR code appears, scan it with the iPhone Camera. Phone and Mac must be on the same Wi-Fi."; echo
npx expo start
