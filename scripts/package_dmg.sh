#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-}"
ARCH="${2:-$(uname -m)}"
if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
  echo "Usage: scripts/package_dmg.sh <version> [arm64|x86_64]" >&2
  exit 1
fi

case "$ARCH" in
  arm64|x86_64) ;;
  *)
    echo "Unsupported architecture: $ARCH" >&2
    echo "Usage: scripts/package_dmg.sh <version> [arm64|x86_64]" >&2
    exit 1
    ;;
esac

APP_NAME="树懒书摘"
EXECUTABLE_NAME="WeReadNotesManager"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist/$VERSION"
mkdir -p "$DIST_DIR"
WORK="$(mktemp -d "$DIST_DIR/.dmg-XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
STAGE_DIR="$WORK/stage"
APP_DIR="$STAGE_DIR/$APP_NAME.app"
BUILD_DIR="$ROOT_DIR/.build/pack-$ARCH"
ASSET_NAME="$APP_NAME-$VERSION-$ARCH.dmg"
DMG_PATH="$WORK/$ASSET_NAME"
if [[ -e "$DIST_DIR/$ASSET_NAME" ]]; then
  echo "已有同名安装包，请先移走：$DIST_DIR/$ASSET_NAME" >&2
  exit 1
fi
ICON_PATH="$ROOT_DIR/Sources/WeReadNotesManager/Resources/AppIcon.icns"

cd "$ROOT_DIR"

if [[ ! -f "$ICON_PATH" ]]; then
  echo "Missing app icon: $ICON_PATH" >&2
  exit 1
fi

swift build -c release --arch "$ARCH" --scratch-path "$BUILD_DIR"

BIN_DIR="$(swift build -c release --arch "$ARCH" --scratch-path "$BUILD_DIR" --show-bin-path)"
EXECUTABLE_PATH="$BIN_DIR/$EXECUTABLE_NAME"
RESOURCE_BUNDLE="$BIN_DIR/WeReadNotesManager_WeReadNotesManager.bundle"

if [[ ! -x "$EXECUTABLE_PATH" ]]; then
  echo "Missing release executable: $EXECUTABLE_PATH" >&2
  exit 1
fi

if command -v lipo >/dev/null; then
  BUILT_ARCH="$(lipo -archs "$EXECUTABLE_PATH" | tr ' ' '\n' | grep -x "$ARCH" || true)"
  if [[ -z "$BUILT_ARCH" ]]; then
    echo "Release executable does not contain expected architecture: $ARCH" >&2
    lipo -archs "$EXECUTABLE_PATH" >&2 || true
    exit 1
  fi
fi

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$STAGE_DIR"

cp "$EXECUTABLE_PATH" "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"
cp "$ICON_PATH" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Sources/WeReadNotesManager/Resources/SidebarLogo.png" "$APP_DIR/Contents/Resources/"
cp "$ROOT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP_DIR/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$APP_DIR/Contents/Info.plist"

if [[ -d "$RESOURCE_BUNDLE" ]]; then
  cp -R "$RESOURCE_BUNDLE" "$APP_DIR/Contents/Resources/"
fi

plutil -lint "$APP_DIR/Contents/Info.plist"

chmod +x "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"
codesign --force --deep --sign - "$APP_DIR"

codesign --verify --strict --deep "$APP_DIR"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
hdiutil verify "$DMG_PATH"

mv "$DMG_PATH" "$DIST_DIR/$ASSET_NAME"
echo "$DIST_DIR/$ASSET_NAME"
