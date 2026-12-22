#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p personal-output/Payload ci-results
xcodebuild -project ScreenMind.xcodeproj -scheme ScreenMind -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build-personal \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build \
  2>&1 | tee ci-results/device-build.log
APP="build-personal/Build/Products/Release-iphoneos/ScreenMind.app"
test -f "$APP/ScreenMind"
test -f "$APP/tessdata/heb.traineddata"
test -f "$APP/tessdata/eng.traineddata"
test -d "$APP/PlugIns/ScreenMindShare.appex"
test -d "$APP/PlugIns/RembloomWidgets.appex"
test "$(find "$APP/PlugIns" -name '*.appex' -maxdepth 1 | wc -l | tr -d ' ')" = "2"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")" = "app.screenmind.next.personal"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/PlugIns/ScreenMindShare.appex/Info.plist")" = "app.screenmind.next.personal.share"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/PlugIns/RembloomWidgets.appex/Info.plist")" = "app.screenmind.next.personal.widgets"
file "$APP/ScreenMind" | grep -q arm64
ditto "$APP" personal-output/Payload/ScreenMind.app
(cd personal-output && zip -qry ScreenMind-Personal-unsigned.ipa Payload)
(cd personal-output && shasum -a 256 ScreenMind-Personal-unsigned.ipa > SHA256.txt)
echo "Device IPA built. Local signing through AltStore is still required." >> "$GITHUB_STEP_SUMMARY"
