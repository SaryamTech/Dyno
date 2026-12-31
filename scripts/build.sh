#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

source scripts/toolchain.sh
BUILD="$PWD/.build/native"
APP="${DYNO_APP_PATH:-$PWD/dist/Dyno.app}"
FLAVOR="${DYNO_BUILD_FLAVOR:-development}"
if [ "$FLAVOR" != "development" ] && [ "$FLAVOR" != "release" ]; then echo "Unknown build flavor" >&2; exit 1; fi
DEFINES=()
if [ "$FLAVOR" = "release" ]; then
  DEFINES=(-D DYNO_RELEASE) # Leaves out the switches for tests: another data folder, other resources.
  python3 scripts/prepare-release.py --check --candidate
  if [[ "${DYNO_SIGN_IDENTITY:--}" != "Developer ID Application:"* ]]; then echo "A release requires a Developer ID Application signing identity." >&2; exit 1; fi
fi
if pgrep -f "^$APP/Contents/MacOS/Dyno$" > /dev/null; then
  echo "Quit Dyno before rebuilding its app bundle." >&2
  exit 1
fi
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources/SystemMedia" "$APP/Contents/Helpers" "$APP/Contents/Frameworks"
rm -f "$APP/Contents/Helpers/DynoMediaHost" "$APP/Contents/Resources/extension-runtime.js"
if [ "$FLAVOR" = "release" ]; then
  python3 scripts/prepare-release.py --app "$APP" --release --candidate
else
  python3 scripts/prepare-release.py --app "$APP"
fi

echo "Building DynoCore for Apple Silicon…"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -O ${DEFINES[@]+"${DEFINES[@]}"} -emit-library -static -emit-module -module-name DynoCore \
  -emit-module-path "$BUILD/DynoCore.swiftmodule" \
  $(swift_sources Sources/DynoCore) -o "$BUILD/libDynoCore.a"

echo "Building the helper that gives Spotlight its shortcut back…"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -O ${DEFINES[@]+"${DEFINES[@]}"} -I "$BUILD" -L "$BUILD" -lDynoCore Sources/DynoShortcutGuard/main.swift -o "$APP/Contents/Helpers/DynoShortcutGuard"

echo "Building the local MCP stdio helper (DynoMCP)…"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -O ${DEFINES[@]+"${DEFINES[@]}"} -I "$BUILD" -L "$BUILD" -lDynoCore Sources/DynoMCP/main.swift -o "$APP/Contents/Helpers/DynoMCP"

echo "Building native Dyno app…"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -O ${DEFINES[@]+"${DEFINES[@]}"} -parse-as-library -module-name Dyno -I "$BUILD" -L "$BUILD" -lDynoCore \
  $(swift_sources Sources/Dyno) -o "$APP/Contents/MacOS/Dyno"

echo "Building system Now Playing adapter…"
bash scripts/build-system-media.sh "$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
cp Vendor/MediaRemoteAdapter/bin/mediaremote-adapter.pl "$APP/Contents/Resources/SystemMedia/"
cp Vendor/MediaRemoteAdapter/{LICENSE,PROVENANCE.md} "$APP/Contents/Resources/SystemMedia/"

cp Sources/Dyno/Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"
echo "Generating app icon…"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" -I "$BUILD" -L "$BUILD" -lDynoCore scripts/GenerateIcon.swift -o "$BUILD/GenerateIcon"
"$BUILD/GenerateIcon" "$BUILD/Dyno.iconset" "$PWD/assets/branding"
iconutil -c icns "$BUILD/Dyno.iconset" -o "$APP/Contents/Resources/Dyno.icns"
plutil -lint "$APP/Contents/Info.plist" "$APP/Contents/Resources/PrivacyInfo.xcprivacy"

# From the inside out. The hardened runtime is always on, so that a permission missing from the entitlements shows up during development.
IDENTITY="${DYNO_SIGN_IDENTITY:--}"
SIGN=(codesign --force --options runtime --sign "$IDENTITY")
if [ "$IDENTITY" != "-" ]; then SIGN+=(--timestamp); fi
"${SIGN[@]}" "$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
for helper in "$APP"/Contents/Helpers/*; do "${SIGN[@]}" --identifier "com.Saryam.Dyno.$(basename "$helper")" "$helper"; done
"${SIGN[@]}" --entitlements packaging/Dyno.entitlements "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
echo "Built: $APP"
echo "Run: open '$APP'"
