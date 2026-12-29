#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/HotspotTTL.app"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$ROOT_DIR/src/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/bin/hotspot-ttl" "$APP_BUNDLE/Contents/Resources/hotspot-ttl"
chmod +x "$APP_BUNDLE/Contents/Resources/hotspot-ttl" "$ROOT_DIR/bin/hotspot-ttl"

swiftc -O -framework AppKit \
  "$ROOT_DIR/src/main.swift" \
  -o "$APP_BUNDLE/Contents/MacOS/HotspotTTL"

codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built $APP_BUNDLE"
