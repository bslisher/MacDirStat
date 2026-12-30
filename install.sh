#!/bin/bash
# Tests, builds, bundles, signs, installs, and launches MacDirStat.app.
set -euo pipefail
cd "$(dirname "$0")"

echo "→ Running tests…"
swift test

echo "→ Building MacDirStat (release)…"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/MacDirStat"

STAGE="build/MacDirStat.app"
rm -rf build
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp "$BIN" "$STAGE/Contents/MacOS/MacDirStat"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"

ICNS="Resources/AppIcon.icns"
if [[ ! -f "$ICNS" || Resources/make-icon.swift -nt "$ICNS" ]]; then
  echo "→ Generating AppIcon.icns…"
  ICONSET="build/AppIcon.iconset"
  mkdir -p "$ICONSET"
  swift Resources/make-icon.swift build/icon-1024.png
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    s2=$((s * 2))
    sips -z $s2 $s2 build/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$ICNS"
  rm -rf "$ICONSET" build/icon-1024.png
fi
cp "$ICNS" "$STAGE/Contents/Resources/AppIcon.icns"

IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk -F'"' '/Developer ID Application|Apple Development/ {print $2; exit}')}"
echo "→ Signing with: ${IDENTITY:-ad-hoc}"
codesign --force --sign "${IDENTITY:--}" "$STAGE"

echo "→ Installing to /Applications/MacDirStat.app…"
pkill -x MacDirStat 2>/dev/null || true
sleep 0.4
DEST="/Applications/MacDirStat.app"
if [ -w /Applications ]; then
  rm -rf "$DEST"
  ditto "$STAGE" "$DEST"
else
  sudo rm -rf "$DEST"
  sudo ditto "$STAGE" "$DEST"
fi
touch "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true

echo "→ Launching MacDirStat…"
open "$DEST"
echo "Done. MacDirStat is installed in /Applications and running in your menu bar."
