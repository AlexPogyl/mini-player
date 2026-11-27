#!/bin/bash
# Builds MiniPlayer.app into ./dist. No Xcode required, Command Line Tools are enough.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="dist/MiniPlayer.app"

echo "==> swift build ($CONFIG)"
swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/MiniPlayer"
if [[ ! -x "$BIN" ]]; then
  echo "Build failed: $BIN not found" >&2
  exit 1
fi

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/MiniPlayer"
cp Info.plist "$APP/Contents/Info.plist"

ditto Resources/MediaRemoteAdapter.framework \
      "$APP/Contents/Resources/MediaRemoteAdapter.framework"
cp Resources/mediaremote-adapter.pl "$APP/Contents/Resources/mediaremote-adapter.pl"
cp Resources/MediaRemoteAdapter-LICENSE "$APP/Contents/Resources/MediaRemoteAdapter-LICENSE"
if [[ -f Resources/AppIcon.icns ]]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
# Fictional artwork used only by the DEBUG demo / repository screenshots.
if [[ -f Resources/DemoCover.png ]]; then
  cp Resources/DemoCover.png "$APP/Contents/Resources/DemoCover.png"
fi
if [[ -f Resources/DemoAppIcon.png ]]; then
  cp Resources/DemoAppIcon.png "$APP/Contents/Resources/DemoAppIcon.png"
fi

# Ad-hoc signature keeps macOS happy about the bundle identity. The private
# MediaRemote framework is loaded by /usr/bin/perl, not by our process.
codesign --force --sign - "$APP/Contents/Resources/MediaRemoteAdapter.framework" >/dev/null 2>&1 || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "==> done: $APP"
