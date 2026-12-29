#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CANDIDATE=false
CHECK_ARGS=(--check)
if [ "${1:-}" = "--candidate" ]; then CANDIDATE=true; CHECK_ARGS+=(--candidate); shift; fi
if [ "${1:-}" = "--preflight" ]; then
  STATUS=0
  python3 scripts/prepare-release.py "${CHECK_ARGS[@]}" || STATUS=1
  if ! security find-identity -v -p codesigning | grep 'Developer ID Application:' > /dev/null; then echo "Missing a valid local Developer ID Application identity with private key." >&2; STATUS=1; fi
  if [ -z "${DYNO_NOTARY_PROFILE:-}" ]; then echo "Set DYNO_NOTARY_PROFILE to a configured notarytool Keychain profile." >&2; STATUS=1; fi
  exit "$STATUS"
fi
: "${DYNO_SIGN_IDENTITY:?Set the exact Developer ID Application identity.}"
: "${DYNO_NOTARY_PROFILE:?Set an existing notarytool Keychain profile. No passwords belong in scripts or repository files.}"
python3 scripts/prepare-release.py "${CHECK_ARGS[@]}"
./scripts/test.sh
VERSION="$(python3 -c 'import json; print(json.load(open("packaging/release.json"))["version"])')"
BUILD_NUMBER="$(python3 -c 'import json; print(json.load(open("packaging/release.json"))["buildNumber"])')"
TEAM="$(python3 -c 'import json; print(json.load(open("packaging/release.json"))["teamID"])')"
KIND="releases"
SUFFIX=""
if [ "$CANDIDATE" = true ]; then KIND="candidates"; SUFFIX="-RC"; fi
OUT="$PWD/dist/$KIND/$VERSION-$BUILD_NUMBER"
if [ -e "$OUT" ]; then echo "Release folder already exists. Use a new build number rather than overwriting a release." >&2; exit 1; fi
mkdir -p "$OUT"
APP="$OUT/Dyno.app"
DYNO_APP_PATH="$APP" DYNO_BUILD_FLAVOR=release ./scripts/build.sh
codesign --verify --deep --strict "$APP"
python3 scripts/check-app.py "$APP" --team "$TEAM"

notarize() {
  local artifact="$1" report="$2"
  xcrun notarytool submit "$artifact" --keychain-profile "$DYNO_NOTARY_PROFILE" --wait --output-format json > "$report"
  python3 - "$report" <<'PY'
import json
import sys
result = json.load(open(sys.argv[1]))
print("Notarization:", result.get("status"), "submission:", result.get("id"))
if result.get("status") != "Accepted":
    raise SystemExit("Apple did not accept this artifact. Retrieve its notary log before continuing.")
PY
}

ditto -c -k --keepParent "$APP" "$OUT/Dyno-notary-submission.zip"
notarize "$OUT/Dyno-notary-submission.zip" "$OUT/app-notarization.json"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"
DMG="$OUT/Dyno-$VERSION$SUFFIX-AppleSilicon.dmg"
bash scripts/package-dmg.sh "$APP" "$DMG"
notarize "$DMG" "$OUT/dmg-notarization.json"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
ditto -c -k --keepParent "$APP" "$OUT/Dyno-$VERSION$SUFFIX-AppleSilicon.zip"
python3 - "$OUT" "$CANDIDATE" <<'PY'
import hashlib
import json
import pathlib
import sys
folder = pathlib.Path(sys.argv[1])
config = json.loads(pathlib.Path("packaging/release.json").read_text())
artifacts = []
for path in sorted(folder.iterdir()):
    if path.suffix in (".dmg", ".zip") and "submission" not in path.name:
        artifacts.append({"file": path.name, "bytes": path.stat().st_size, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
(folder / "SHA256SUMS.txt").write_text("".join(f"{item['sha256']}  {item['file']}\n" for item in artifacts))
(folder / "release-manifest.json").write_text(json.dumps({"bundleIdentifier": config["bundleIdentifier"], "teamID": config["teamID"], "version": config["version"], "build": config["buildNumber"], "releaseCandidate": sys.argv[2] == "true", "architecture": "arm64", "minimumMacOS": "14.0", "legalVersion": config["legalVersion"], "artifacts": artifacts}, indent=2) + "\n")
PY
if [ "$CANDIDATE" = true ]; then echo "Signed/notarized candidate for QA only, not approved for public distribution: $OUT"; else echo "Apple-accepted, signed and stapled release artifacts: $OUT"; fi
echo "Perform the clean-Mac installation smoke test before publishing the download."
