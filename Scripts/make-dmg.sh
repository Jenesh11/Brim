#!/usr/bin/env bash
# Packages dist/Brim.app into dist/Brim-<version>.dmg with an Applications shortcut.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/dist/Brim.app"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
DMG="$ROOT/dist/Brim-$VERSION.dmg"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

[[ -d "$APP" ]] || { echo "Run ./Scripts/build-app.sh first" >&2; exit 1; }

cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG"
hdiutil create -volname "Brim" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
echo "✓ $DMG"
