#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

swift build -c release --product TermLens
BIN_DIR="$(swift build -c release --show-bin-path)"
APP_DIR="$ROOT/.build/TermLens.app"
INSTALL_DIR="/Applications/TermLens.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/TermLens" "$APP_DIR/Contents/MacOS/TermLens"
cp "$ROOT/AppBundle/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/AppBundle/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - \
  --requirements '=designated => identifier "com.termlens.app"' \
  "$APP_DIR"

"$APP_DIR/Contents/MacOS/TermLens" --self-test
codesign --verify --deep --strict "$APP_DIR"

pkill -f '/TermLens.app/Contents/MacOS/TermLens' 2>/dev/null || true
rm -rf "$INSTALL_DIR"
ditto "$APP_DIR" "$INSTALL_DIR"
rm -rf "$APP_DIR"
rm -rf "$ROOT/dist/TermLens.app"
rmdir "$ROOT/dist" 2>/dev/null || true

echo "$INSTALL_DIR"
