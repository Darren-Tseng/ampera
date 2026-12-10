#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

export TMPDIR="$PWD/.tmp"
mkdir -p "$TMPDIR" .build/modulecache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modulecache"

echo "==> Building Ampera (release)"
swift build --disable-sandbox -c release --product Ampera \
  -Xswiftc -module-cache-path -Xswiftc "$PWD/.build/modulecache" \
  -Xcc -fmodules-cache-path="$PWD/.build/modulecache"

BIN_DIR="$(swift build --disable-sandbox -c release --show-bin-path)"
APP="build/Ampera.app"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Ampera" "$APP/Contents/MacOS/Ampera"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/Ampera"

echo "==> Ad-hoc signing"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "(codesign skipped)"

echo "==> Done: $PWD/$APP"
echo "    open \"$PWD/$APP\""
