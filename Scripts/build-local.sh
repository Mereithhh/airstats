#!/bin/bash
# Fast local single-architecture build script for Apple Silicon development without Xcode.
# Usage:
#   Scripts/build-local.sh           -> release arm64 .app bundle
#   Scripts/build-local.sh debug     -> debug arm64 .app bundle
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
CONFIG="${1:-release}"
if [ "$#" -gt 0 ]; then shift; fi

# Use MacOSX26.5 SDK when running under CLT-only macOS 27 where SwiftUIMacros is absent.
if [ -z "${SDKROOT:-}" ] && [ ! -d "/Applications/Xcode.app" ]; then
  if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  fi
fi

EXTRA_FLAGS=(--build-system native)
if [ "$CONFIG" = release ]; then
  EXTRA_FLAGS+=(-Xswiftc -Osize)
fi

swift build -c "$CONFIG" "${EXTRA_FLAGS[@]}" "$@"
BIN_DIR="$(swift build -c "$CONFIG" "${EXTRA_FLAGS[@]}" --show-bin-path "$@")"

BINARY="$BIN_DIR/AirStats"
SPARKLE="$BIN_DIR/Sparkle.framework"
BUNDLE="$BIN_DIR/AirStats_AirStatUI.bundle"

for required in "$BINARY" "$SPARKLE" "$BUNDLE"; do
  if [ ! -e "$required" ]; then
    echo "error: expected build product missing: $required" >&2
    exit 1
  fi
done

APP="$BIN_DIR/AirStats.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cp "$BINARY" "$APP/Contents/MacOS/AirStats"
if [ "$CONFIG" = release ]; then
  strip -x "$APP/Contents/MacOS/AirStats" || true
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

cp -R "$BUNDLE" "$APP/Contents/Resources/"
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"

for part in Headers PrivateHeaders Modules; do
  rm -rf "$APP/Contents/Frameworks/Sparkle.framework/$part" \
    "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/$part"
done

codesign --force --deep --sign - --timestamp=none "$APP" >/dev/null 2>&1 || {
  echo "warning: codesign failed; the app may still run" >&2
}

echo "$APP"
