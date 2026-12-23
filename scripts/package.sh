#!/usr/bin/env bash
# Builds the Release app and packages it as a .dmg you can install by dragging.
# Safe to run from any directory.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
cd "$ROOT"

bash scripts/run.sh --release --no-launch

APP="$ROOT/build/DerivedData/Build/Products/Release/Amswams.app"
if [ ! -d "$APP" ]; then
  echo "missing $APP" >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
STAGE="$ROOT/build/Amswams"
DMG="$ROOT/build/Amswams-$VERSION.dmg"

rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/Amswams.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -quiet -srcfolder "$STAGE" -ov -format UDZO "$DMG"

echo "[package] $DMG"
echo "[package] install: open the disk image and drag Amswams to Applications"
