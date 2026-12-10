#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

export TMPDIR="$PWD/.tmp"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modulecache"
mkdir -p "$TMPDIR" "$CLANG_MODULE_CACHE_PATH"

echo "==> Drawing 1024px master icon"
swiftc -O -target arm64-apple-macos14.0 -sdk "$(xcrun --show-sdk-path)" \
  -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
  -Xcc -fmodules-cache-path="$CLANG_MODULE_CACHE_PATH" \
  -o .tmp/make-icon scripts/make-icon.swift
./.tmp/make-icon .tmp/AppIcon-1024.png

ICONSET=".tmp/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
cp .tmp/AppIcon-1024.png "$ICONSET/icon_512x512@2x.png"
for size in 16 32 128 256; do
  sips -z "$size" "$size" .tmp/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" .tmp/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
sips -z 512 512 .tmp/AppIcon-1024.png --out "$ICONSET/icon_512x512.png" >/dev/null

iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
echo "==> Done: Resources/AppIcon.icns"
