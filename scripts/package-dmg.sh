#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
PREVIEW=false
if [ "${1:-}" = "--preview" ]; then PREVIEW=true; shift; fi
APP="${1:?Pass the app bundle path}"
OUTPUT="${2:?Pass the output DMG path}"
if [ -e "$OUTPUT" ]; then echo "Refusing to overwrite an existing installer: $OUTPUT" >&2; exit 1; fi
codesign --verify --deep --strict "$APP"
if [ "$PREVIEW" = false ]; then
  if ! codesign -dvv "$APP" 2>&1 | grep 'Authority=Developer ID Application:' > /dev/null; then echo "Public DMGs require a Developer ID signed app." >&2; exit 1; fi
  xcrun stapler validate "$APP"
  spctl --assess --type execute "$APP"
fi
source scripts/toolchain.sh
TOOLS="$PWD/.build/dmg-tools"
if [ ! -x "$TOOLS/bin/python3" ]; then python3 -m venv "$TOOLS"; fi
"$TOOLS/bin/pip" install --quiet --disable-pip-version-check --only-binary :all: --require-hashes -r packaging/dmg/requirements.txt

mkdir -p "$(dirname "$OUTPUT")"
WORK="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
STAGE="$WORK/stage"
MOUNT=""
clean() { if [ -n "$MOUNT" ]; then hdiutil detach "$MOUNT" -quiet || return 0; fi; rm -rf "$WORK"; }
trap clean EXIT

# What people see is Dyno and the Applications folder. The terms are in the app: at the first start and in Settings.
mkdir -p "$STAGE/.background"
ditto "$APP" "$STAGE/Dyno.app"
ln -s /Applications "$STAGE/Applications"
cp "$APP/Contents/Resources/Dyno.icns" "$STAGE/.VolumeIcon.icns"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" scripts/DrawInstaller.swift -o "$WORK/draw"
"$WORK/draw" "$WORK/installer.png" 1
"$WORK/draw" "$WORK/installer@2x.png" 2
tiffutil -cathidpicheck "$WORK/installer.png" "$WORK/installer@2x.png" -out "$STAGE/.background/installer.tiff"

hdiutil create -volname "Dyno" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$WORK/layout.dmg"
MOUNT="$(hdiutil attach "$WORK/layout.dmg" -nobrowse -noautoopen -owners off -plist | python3 -c 'import plistlib,sys; print(next(e["mount-point"] for e in plistlib.loads(sys.stdin.buffer.read())["system-entities"] if "mount-point" in e))')"
"$TOOLS/bin/python3" scripts/dmg-layout.py "$MOUNT"
SetFile -a C "$MOUNT"
SetFile -a V "$MOUNT/.VolumeIcon.icns" "$MOUNT/.background"
rm -rf "$MOUNT/.fseventsd" "$MOUNT/.Trashes"
VISIBLE="$(ls "$MOUNT")"
if [ "$VISIBLE" != "$(printf 'Applications\nDyno.app')" ]; then echo "The installer shows more than Dyno and Applications: $VISIBLE" >&2; exit 1; fi
sync
hdiutil detach "$MOUNT" -quiet
MOUNT=""
hdiutil convert "$WORK/layout.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUTPUT"
hdiutil verify "$OUTPUT"
if [ "$PREVIEW" = false ]; then
  : "${DYNO_SIGN_IDENTITY:?Set the Developer ID Application identity.}"
  codesign --force --timestamp --sign "$DYNO_SIGN_IDENTITY" "$OUTPUT"
  codesign --verify --strict "$OUTPUT"
fi
if [ "$PREVIEW" = true ]; then echo "Development preview: not signed with Developer ID and not notarized. Do not give it to customers."; fi
echo "Installer: $OUTPUT"
