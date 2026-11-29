#!/usr/bin/env bash
# Builds dist/Brim.app from the Swift package: compiles the app and the media
# bridge, assembles the bundle, and signs it (ad hoc unless SIGN_IDENTITY is set).
#
#   CONFIG=debug ./Scripts/build-app.sh
#   ARCHS="arm64 x86_64" ./Scripts/build-app.sh                  # universal build
#   SIGN_IDENTITY="Developer ID Application: …" ./Scripts/build-app.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Brim"
CONFIG="${CONFIG:-release}"
BUNDLE_ID="${BUNDLE_ID:-dev.brim.Brim}"
VERSION="${VERSION:-$(tr -d '[:space:]' < "$ROOT/VERSION")}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
ARCHS="${ARCHS:-$(uname -m)}"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

SWIFT_ARCH_FLAGS=()
CLANG_ARCH_FLAGS=()
for arch in $ARCHS; do
  SWIFT_ARCH_FLAGS+=(--arch "$arch")
  CLANG_ARCH_FLAGS+=(-arch "$arch")
done

echo "▸ Building $APP_NAME $VERSION ($BUILD_NUMBER) — $CONFIG, $ARCHS"
swift build --package-path "$ROOT" -c "$CONFIG" "${SWIFT_ARCH_FLAGS[@]}" --product "$APP_NAME"
BIN_DIR="$(swift build --package-path "$ROOT" -c "$CONFIG" "${SWIFT_ARCH_FLAGS[@]}" --show-bin-path)"

echo "▸ Assembling bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/MediaBridge"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy \
  -c "Set :CFBundleIdentifier $BUNDLE_ID" \
  -c "Set :CFBundleShortVersionString $VERSION" \
  -c "Set :CFBundleVersion $BUILD_NUMBER" \
  "$APP/Contents/Info.plist"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "▸ Building media bridge"
xcrun clang -dynamiclib -fobjc-arc -O2 -Wall \
  "${CLANG_ARCH_FLAGS[@]}" -mmacosx-version-min=14.0 \
  -framework Foundation \
  -install_name @rpath/libBrimMediaBridge.dylib \
  -o "$APP/Contents/Resources/MediaBridge/libBrimMediaBridge.dylib" \
  "$ROOT/Bridge/BrimMediaBridge.m"
cp "$ROOT/Bridge/media-bridge.pl" "$APP/Contents/Resources/MediaBridge/media-bridge.pl"

echo "▸ Signing with identity: $SIGN_IDENTITY"
TIMESTAMP_FLAG="--timestamp"
[[ "$SIGN_IDENTITY" == "-" ]] && TIMESTAMP_FLAG="--timestamp=none"
codesign --force "$TIMESTAMP_FLAG" --sign "$SIGN_IDENTITY" \
  "$APP/Contents/Resources/MediaBridge/libBrimMediaBridge.dylib"
codesign --force "$TIMESTAMP_FLAG" --options runtime \
  --entitlements "$ROOT/Resources/Brim.entitlements" \
  --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"

echo "✓ Built $APP"
