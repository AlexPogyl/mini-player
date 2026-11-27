#!/bin/bash
# Builds and installs MiniPlayer into /Applications, then launches it.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build.sh

echo "==> quitting old copy"
osascript -e 'tell application "MiniPlayer" to quit' >/dev/null 2>&1 || true
pkill -f '/MiniPlayer.app/Contents/MacOS/MiniPlayer' >/dev/null 2>&1 || true
sleep 0.4

echo "==> installing to /Applications"
rm -rf "/Applications/MiniPlayer.app"
ditto "dist/MiniPlayer.app" "/Applications/MiniPlayer.app"

echo "==> launching"
open "/Applications/MiniPlayer.app"
echo "Installed /Applications/MiniPlayer.app"
