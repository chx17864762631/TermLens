#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
RELEASE_DIR="$ROOT/release"
ARCH="${1:-$(arch)}"

case "$ARCH" in
  arm64|x86_64) ;;
  *)
    echo "Unsupported architecture: $ARCH" >&2
    exit 2
    ;;
esac

swift build -c release --arch "$ARCH" --product TermLens
BIN_DIR=$(swift build -c release --arch "$ARCH" --show-bin-path)

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/AppBundle/Info.plist")
NAME="TermLens-${VERSION}-macos-$ARCH"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP_PATH="$STAGE/TermLens.app"
DMG_SOURCE="$STAGE/dmg-source"

mkdir -p "$RELEASE_DIR"
rm -f "$RELEASE_DIR/$NAME.dmg" "$RELEASE_DIR/$NAME.pkg" "$RELEASE_DIR/$NAME.sha256"

mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
cp "$BIN_DIR/TermLens" "$APP_PATH/Contents/MacOS/TermLens"
cp "$ROOT/AppBundle/Info.plist" "$APP_PATH/Contents/Info.plist"
cp "$ROOT/AppBundle/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - \
  --requirements '=designated => identifier "com.termlens.app"' \
  "$APP_PATH"

codesign --verify --deep --strict "$APP_PATH"
file "$APP_PATH/Contents/MacOS/TermLens" | grep -q "$ARCH"

if [[ "$ARCH" == "$(arch)" ]]; then
  "$APP_PATH/Contents/MacOS/TermLens" --self-test
fi

mkdir -p "$DMG_SOURCE"
ditto "$APP_PATH" "$DMG_SOURCE/TermLens.app"
ln -s /Applications "$DMG_SOURCE/应用程序"

hdiutil create \
  -volname "TermLens" \
  -srcfolder "$DMG_SOURCE" \
  -ov \
  -format UDZO \
  "$RELEASE_DIR/$NAME.dmg" >/dev/null

pkgbuild \
  --component "$APP_PATH" \
  --install-location /Applications \
  "$RELEASE_DIR/$NAME.pkg"

(cd "$RELEASE_DIR" && shasum -a 256 "$NAME.dmg" "$NAME.pkg" > "$NAME.sha256")

echo "$RELEASE_DIR/$NAME.dmg"
echo "$RELEASE_DIR/$NAME.pkg"
echo "$RELEASE_DIR/$NAME.sha256"
