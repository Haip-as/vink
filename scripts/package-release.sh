#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
STAGING_DIR="$DIST_DIR/dmg-staging"
APP_BUNDLE="$DIST_DIR/Vink.app"
ZIP_PATH="$DIST_DIR/Vink-macOS.zip"
DMG_PATH="$DIST_DIR/Vink-macOS.dmg"

mkdir -p "$DIST_DIR"

if [ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  echo "Generating AppIcon.icns..."
  swift "$ROOT_DIR/scripts/generate-icon.swift" "$ROOT_DIR/Resources/AppIcon.icns"
fi

cd "$ROOT_DIR"

echo "Building Universal macOS release binaries (arm64 + x86_64)..."
if swift build -c release --arch arm64 --arch x86_64; then
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
else
  echo "Universal build unavailable on this toolchain; falling back to native arch..."
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
fi

echo "Packaging Vink.app..."
rm -rf "$APP_BUNDLE" "$ZIP_PATH" "$DMG_PATH" "$STAGING_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$BIN_DIR/Vink" "$APP_BUNDLE/Contents/MacOS/Vink"
cp "$BIN_DIR/vink-hook" "$APP_BUNDLE/Contents/MacOS/vink-hook"
chmod +x "$APP_BUNDLE/Contents/MacOS/Vink" "$APP_BUNDLE/Contents/MacOS/vink-hook"

codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

echo "Creating ZIP archive..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "Creating drag-to-Applications DMG..."
mkdir -p "$STAGING_DIR"
cp -R "$APP_BUNDLE" "$STAGING_DIR/Vink.app"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create \
  -volname "Vink" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

rm -rf "$STAGING_DIR"

echo "Done!"
echo "  DMG: $DMG_PATH ($(du -h "$DMG_PATH" | cut -f1))"
echo "  ZIP: $ZIP_PATH ($(du -h "$ZIP_PATH" | cut -f1))"
