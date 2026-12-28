#!/bin/zsh
# Opens the built app and has it draw its own tabs, so their look can be checked without installing it.
set -uo pipefail
cd "$(dirname "$0")/.."
source brand.env
SCHEME="${${(L)APP_NAME}//[^a-z0-9]/}"
SHOTS="$PWD/out/pictures"; mkdir -p "$SHOTS"
defaults write "$BUNDLE_ID" debugURLs -bool YES
defaults write "$BUNDLE_ID" onboarded -bool YES
MOUNT="$(mktemp -d)"
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "out/$APP_NAME.dmg" >/dev/null
rm -rf "/tmp/$APP_NAME.app"; cp -R "$MOUNT/$APP_NAME.app" /tmp/
hdiutil detach "$MOUNT" >/dev/null
open "/tmp/$APP_NAME.app"; sleep 8
for tab in today needs ask focus help; do
  open "$SCHEME://debug/snapshot?mode=expanded&tab=$tab&delay=1.5&path=$SHOTS/$tab.png"; sleep 4
done
open "$SCHEME://debug/snapshot?mode=compact&delay=1.5&path=$SHOTS/closed.png"; sleep 4
pgrep -x "$APP_NAME" >/dev/null && echo "still running" || echo "the app is not running"
ls -l "$SHOTS"
