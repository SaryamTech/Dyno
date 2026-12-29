#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${DYNO_APP_PATH:-$PWD/dist/Dyno.app}"
if [ ! -x "$APP/Contents/MacOS/Dyno" ]; then
  echo "Build the packaged app first." >&2
  exit 1
fi
if [ "$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")" = "com.Saryam.Dyno" ]; then
  echo "The release app has no such check. Use a development build." >&2
  exit 1
fi
echo "This explicit network test searches Apple Maps for London and fetches MET Norway data with HTTP caching. It does not load or change your app state."
"$APP/Contents/MacOS/Dyno" --weather-smoke
