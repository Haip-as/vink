#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Vink.app"
ZIP_PATH="$DIST_DIR/Vink-macOS.zip"

mkdir -p "$DIST_DIR"

if [ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  swift "$ROOT_DIR/scripts/generate-icon.swift" "$ROOT_DIR/Resources/AppIcon.icns"
fi

cd "$ROOT_DIR"
echo "Building release binaries..."
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP_BUNDLE" "$ZIP_PATH"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$BIN_DIR/Vink" "$APP_BUNDLE/Contents/MacOS/Vink"
cp "$BIN_DIR/vink-hook" "$APP_BUNDLE/Contents/MacOS/vink-hook"
chmod +x "$APP_BUNDLE/Contents/MacOS/Vink" "$APP_BUNDLE/Contents/MacOS/vink-hook"

codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
echo "Created release archive: $ZIP_PATH"
