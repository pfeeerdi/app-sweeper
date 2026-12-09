#!/bin/bash
# Builds "App Sweeper.app" (arm64 + x86_64) into build/.
#
#   scripts/build-app.sh [version] [build-number]
#
# With SIGN_IDENTITY set (e.g. "Developer ID Application: Name (TEAMID)") the app is signed for
# notarization: hardened runtime and a secure timestamp. Without it, it is signed ad hoc, which
# is enough to run it on this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-0.0.0}"
BUILD="${2:-1}"
APP="build/App Sweeper.app"

swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/AppSweeper" "$APP/Contents/MacOS/AppSweeper"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Icon: one 1024 px PNG, every size macOS wants
ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"
echo "Built $APP ($VERSION, build $BUILD)"
