#!/usr/bin/env bash
set -euo pipefail

PRODUCT_NAME="CheckSSD"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGURATION="${1:-release}"

cd "$ROOT_DIR"

swift build -c "$CONFIGURATION"
BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"

APP_DIR="$ROOT_DIR/dist/$PRODUCT_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$ROOT_DIR/Packaging/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$BIN_DIR/$PRODUCT_NAME" "$MACOS_DIR/$PRODUCT_NAME"
chmod 755 "$MACOS_DIR/$PRODUCT_NAME"

if [[ -f "$ROOT_DIR/Packaging/$PRODUCT_NAME.icns" ]]; then
    cp "$ROOT_DIR/Packaging/$PRODUCT_NAME.icns" "$RESOURCES_DIR/$PRODUCT_NAME.icns"
else
    echo "warning: Packaging/$PRODUCT_NAME.icns not found; the app will have no icon" >&2
fi

if command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$APP_DIR" >/dev/null
else
    echo "warning: codesign not found; the app is not signed" >&2
fi

echo "$APP_DIR"
