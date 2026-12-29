#!/bin/bash

mkdir -p .build
# Every Swift file below a source folder, including subfolders. Paths contain no spaces.
swift_sources() { find "$@" -name '*.swift' | sort; }
# Compile files in parallel; one frontend per performance core is enough.
JOBS="$(sysctl -n hw.perflevel0.logicalcpu 2>/dev/null || echo 4)"
SDK="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
if [ -z "${SDKROOT:-}" ]; then
  check_sdk() {
    printf 'import Foundation\n' | xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 \
      -sdk "$1" -typecheck - > .build/sdk-probe.log 2>&1
  }
  if ! check_sdk "$SDK"; then
    echo "Default SDK does not match this compiler; looking for a compatible installed SDK…"
    DEVELOPER="$(xcode-select -p)"
    FOUND_SDK=""
    while IFS= read -r candidate; do
      if [ -d "$candidate" ] && [ "$candidate" != "$SDK" ] && check_sdk "$candidate"; then
        FOUND_SDK="$candidate"
        break
      fi
    done < <(printf '%s\n' "$DEVELOPER"/SDKs/MacOSX*.sdk "$DEVELOPER"/Platforms/MacOSX.platform/Developer/SDKs/MacOSX*.sdk | sort -r)
    if [ -z "$FOUND_SDK" ]; then
      echo "No compatible macOS SDK found. Select a matching Xcode/Command Line Tools installation, or set SDKROOT." >&2
      cat .build/sdk-probe.log >&2
      exit 1
    fi
    SDK="$FOUND_SDK"
  fi
fi
echo "Using SDK: $SDK"
