#!/usr/bin/env bash
# Builds build/Dicto.app (release, ad-hoc signed). Run from anywhere.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="Dicto"
VERSION="${VERSION:-$(tr -d '[:space:]' < VERSION)}"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"

[[ "$(uname -m)" == "arm64" ]] || { echo "error: Dicto targets Apple Silicon (arm64)." >&2; exit 1; }

echo "▸ swift build -c release"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "▸ Assembling $APP (version $VERSION)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"

# SwiftPM resource bundles (e.g. KeyboardShortcuts' localizations). Without them Bundle.module aborts at runtime.
shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do
  cp -R "$bundle" "$APP/Contents/Resources/"
done
shopt -u nullglob

# App icon: assets/icon.png (1024x1024) -> AppIcon.icns
ICON_SRC="$ROOT/assets/icon.png"
if [[ -f "$ICON_SRC" ]]; then
  width="$(sips -g pixelWidth "$ICON_SRC" | awk '/pixelWidth/ {print $2}')"
  height="$(sips -g pixelHeight "$ICON_SRC" | awk '/pixelHeight/ {print $2}')"
  if [[ "$width" != "$height" || "$width" -lt 1024 ]]; then
    echo "warning: assets/icon.png is ${width}x${height}; expected a square image of at least 1024x1024." >&2
  fi
  echo "▸ Building AppIcon.icns"
  ICONSET="$BUILD_DIR/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET"
else
  echo "warning: assets/icon.png not found; building without a custom icon." >&2
fi

echo "▸ Ad-hoc code signing"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "✔ Built $APP"
