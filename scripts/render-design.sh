#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/toolchain.sh
BUILD="$PWD/.build/design-render"
mkdir -p "$BUILD"
RENDER_APP="$BUILD/RenderDesign.app"
mkdir -p "$RENDER_APP/Contents/MacOS"
python3 scripts/prepare-release.py --app "$RENDER_APP"
python3 - "$RENDER_APP/Contents/Info.plist" <<'PY'
import pathlib
import plistlib
import sys
path = pathlib.Path(sys.argv[1])
info = plistlib.loads(path.read_bytes())
info["CFBundleExecutable"] = "RenderDesign"
info["CFBundleIdentifier"] = "com.Saryam.Dyno.DesignPreview"
info["CFBundleName"] = "Dyno Design Preview"
path.write_bytes(plistlib.dumps(info))
PY
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -Onone -emit-library -static -emit-module -module-name DynoCore \
  -emit-module-path "$BUILD/DynoCore.swiftmodule" $(swift_sources Sources/DynoCore) -o "$BUILD/libDynoCore.a"
xcrun swiftc -j "$JOBS" -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
  -D DYNO_HOSTED -parse-as-library -I "$BUILD" -L "$BUILD" -lDynoCore \
  $(swift_sources Sources/Dyno) Tests/DynoCoreTests/StandInHotkeys.swift scripts/RenderDesign.swift -o "$RENDER_APP/Contents/MacOS/RenderDesign"
rm -rf "$BUILD/data"
# In the pictures of the README it is always about ten in the morning.
if [[ " $* " == *" page "* ]]; then
  HOURS=$(( 10 - 10#$(date -u +%H) ))
  [ "$HOURS" -ge -12 ] || HOURS=$(( HOURS + 24 ))
  [ "$HOURS" -lt 0 ] && export TZ="Etc/GMT+$(( -HOURS ))" || export TZ="Etc/GMT-$HOURS"
fi
DYNO_DATA_DIR="$BUILD/data" DYNO_RESOURCES="$PWD/Sources/Dyno/Resources" "$RENDER_APP/Contents/MacOS/RenderDesign" "${1:-$BUILD/images}" "${@:2}"
