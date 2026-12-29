#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/toolchain.sh
BUILD="$PWD/.build/tests-native"
mkdir -p "$BUILD"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -Onone -enable-testing -emit-library -static -emit-module -module-name DynoCore \
  -emit-module-path "$BUILD/DynoCore.swiftmodule" $(swift_sources Sources/DynoCore) -o "$BUILD/libDynoCore.a"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -D DYNO_STANDALONE_TESTS -I "$BUILD" -L "$BUILD" -lDynoCore \
  $(swift_sources Tests/DynoCoreTests Tests/ManualRunner) -o "$BUILD/DynoCoreTests"
"$BUILD/DynoCoreTests"
echo "Building app-level regression cases…"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -Onone -D DYNO_HOSTED -D DYNO_STANDALONE_TESTS -module-name DynoApp -I "$BUILD" -L "$BUILD" -lDynoCore \
  $(swift_sources Sources/Dyno Tests/DynoAppTests Tests/ManualRunner) Tests/DynoCoreTests/{TestCase,StandInHotkeys}.swift -o "$BUILD/DynoAppTests"
rm -rf "$BUILD/data"
DYNO_DATA_DIR="$BUILD/data" DYNO_RESOURCES="$PWD/Sources/Dyno/Resources" "$BUILD/DynoAppTests"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -Onone -I "$BUILD" -L "$BUILD" -lDynoCore Sources/DynoMediaHost/main.swift -o "$BUILD/DynoMediaHost"
node scripts/test-browser-bridge.mjs "$BUILD/DynoMediaHost"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -Onone -parse-as-library -I "$BUILD" -L "$BUILD" -lDynoCore \
  Sources/Dyno/MediaService.swift Sources/Dyno/SystemMediaAdapter.swift Sources/Dyno/MediaError.swift Sources/Dyno/Preferences.swift \
  Tests/MediaServiceRegression/main.swift -o "$BUILD/MediaServiceRegression"
"$BUILD/MediaServiceRegression"
python3 -B -m unittest discover -s Tests/ReleasePackaging -p 'test_*.py'
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -Onone -parse-as-library -I "$BUILD" -L "$BUILD" -lDynoCore \
  Sources/Dyno/WeatherService.swift Sources/Dyno/MediaError.swift Tests/WeatherTransport/main.swift -o "$BUILD/WeatherTransportTests"
"$BUILD/WeatherTransportTests"
