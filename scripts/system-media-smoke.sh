#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/toolchain.sh
BUILD="$PWD/.build/system-media-smoke"
mkdir -p "$BUILD"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -parse-as-library -I .build/native -L .build/native -lDynoCore \
  Sources/Dyno/SystemMediaAdapter.swift Sources/Dyno/MediaError.swift \
  Tests/SystemMediaSmoke/main.swift -o "$BUILD/SystemMediaSmoke"
"$BUILD/SystemMediaSmoke" "$PWD/dist/Dyno.app"
