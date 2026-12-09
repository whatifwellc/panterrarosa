#!/bin/sh
# Builds the app and wraps it in a compressed disk image: app/build/PanterraRosa-Ultimate-Game-Trainer.dmg
set -eu
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$("$APP_DIR/scripts/make_app.sh" release | tail -1)"
STAGE="${TMPDIR:-/tmp}/panterrarosa-dmg"
DMG="$APP_DIR/build/PanterraRosa-Ultimate-Game-Trainer.dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "$APP_DIR/../README.md" "$STAGE/README.md" 2>/dev/null || true
hdiutil create -volname "PanterraRosa Ultimate Game Trainer" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "$DMG"
