#!/bin/bash
# Packages an Apple Silicon Release AirStats.app into distributable DMG + ZIP + SHA256SUMS.
# Usage: Scripts/package-dmg.sh [output-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

OUT_DIR="${1:-$ROOT/.build/dist}"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

APP_PATH="$(Scripts/build-local.sh release | tail -n 1)"
if [ ! -d "$APP_PATH" ]; then
  echo "error: release app bundle not found at $APP_PATH" >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

ditto "$APP_PATH" "$STAGE/AirStats.app"
ln -s /Applications "$STAGE/Applications"

DMG_PATH="$OUT_DIR/AirStats-arm64.dmg"
ZIP_PATH="$OUT_DIR/AirStats-arm64.zip"

hdiutil create \
  -volname "AirStats" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH" >/dev/null

ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

(
  cd "$OUT_DIR"
  shasum -a 256 AirStats-arm64.dmg AirStats-arm64.zip > SHA256SUMS.txt
)

echo "Built release artifacts:"
ls -lh "$OUT_DIR"
cat "$OUT_DIR/SHA256SUMS.txt"
