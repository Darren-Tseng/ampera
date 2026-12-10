#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

bash scripts/build-app.sh

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
STAGING=".tmp/dmg-staging"
OUT="build/Ampera-${VERSION}.dmg"

echo "==> Preparing DMG staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R build/Ampera.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"

echo "==> Creating $OUT"
rm -f "$OUT"
hdiutil create -volname "Ampera" -srcfolder "$STAGING" -ov -format UDZO "$OUT" >/dev/null
rm -rf "$STAGING"

echo "==> Done: $PWD/$OUT"
