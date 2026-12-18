#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Vink.app"
HOOK_INSTALL_DIR="$HOME/.vink/bin"
SESSIONS_DIR="$HOME/.vink/sessions"

if [ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  echo "Generating AppIcon.icns..."
  swift "$ROOT_DIR/scripts/generate-icon.swift" "$ROOT_DIR/Resources/AppIcon.icns"
fi

echo "Building Vink (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"

echo "Packaging Vink.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$BIN_DIR/Vink" "$APP_BUNDLE/Contents/MacOS/Vink"
cp "$BIN_DIR/vink-hook" "$APP_BUNDLE/Contents/MacOS/vink-hook"
chmod +x "$APP_BUNDLE/Contents/MacOS/Vink" "$APP_BUNDLE/Contents/MacOS/vink-hook"

codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

echo "Installing vink-hook to $HOOK_INSTALL_DIR..."
mkdir -p "$HOOK_INSTALL_DIR" "$SESSIONS_DIR"
cp "$BIN_DIR/vink-hook" "$HOOK_INSTALL_DIR/vink-hook"
chmod +x "$HOOK_INSTALL_DIR/vink-hook"
codesign --force --sign - "$HOOK_INSTALL_DIR/vink-hook" 2>/dev/null || true

USER_APPS="$HOME/Applications"
mkdir -p "$USER_APPS"
rm -rf "$USER_APPS/Vink.app"
cp -R "$APP_BUNDLE" "$USER_APPS/Vink.app"

echo "Done!"
echo "  App:  $USER_APPS/Vink.app"
echo "  Hook: $HOOK_INSTALL_DIR/vink-hook"
