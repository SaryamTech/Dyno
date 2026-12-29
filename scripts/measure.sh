#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/toolchain.sh
BUILD="$PWD/.build/measure"
mkdir -p "$BUILD"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -O -emit-library -static -emit-module -module-name DynoCore \
  -emit-module-path "$BUILD/DynoCore.swiftmodule" $(swift_sources Sources/DynoCore) -o "$BUILD/libDynoCore.a"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -O -D DYNO_HOSTED -parse-as-library -I "$BUILD" -L "$BUILD" -lDynoCore \
  $(swift_sources Sources/Dyno) scripts/Measure.swift -o "$BUILD/Measure"
rm -rf "$BUILD/data"
DYNO_DATA_DIR="$BUILD/data" DYNO_RESOURCES="$PWD/Sources/Dyno/Resources" "$BUILD/Measure" "$@"
