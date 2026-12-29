#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/toolchain.sh
FRAMEWORK="${1:?Pass the output framework path}"
SOURCE="$PWD/Vendor/MediaRemoteAdapter"
mkdir -p "$FRAMEWORK/Versions/A/Resources"
SOURCES=()
for FILE in "$SOURCE"/src/adapter/*.m "$SOURCE"/src/private/*.m "$SOURCE"/src/utility/*.m; do
  if [[ "$FILE" != */test.m ]]; then SOURCES+=("$FILE"); fi
done
xcrun clang -target arm64-apple-macos14.0 -isysroot "$SDK" -O2 -fobjc-arc -fvisibility=default \
  -dynamiclib -install_name '@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter' \
  -I "$SOURCE/include" -I "$SOURCE/src" "${SOURCES[@]}" \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -o "$FRAMEWORK/Versions/A/MediaRemoteAdapter"
cat > "$FRAMEWORK/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.Saryam.Dyno.MediaRemoteAdapter</string>
<key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
</dict></plist>
PLIST
ln -sfn A "$FRAMEWORK/Versions/Current"
ln -sfn Versions/Current/MediaRemoteAdapter "$FRAMEWORK/MediaRemoteAdapter"
ln -sfn Versions/Current/Resources "$FRAMEWORK/Resources"
