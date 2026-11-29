#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=HuddleHelper.app
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/HuddleHelper" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
# identifier-only requirement keeps the privacy grants across rebuilds (ad-hoc cdhash changes every build)
codesign --force --sign - --identifier local.huddlehelper \
  --requirements '=designated => identifier "local.huddlehelper"' "$APP"
rm -rf /Applications/"$APP" && cp -R "$APP" /Applications/
echo /Applications/"$APP"
