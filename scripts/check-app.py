"""Checks a built release app before it goes to Apple: every executable in it, its identity, permissions and leftovers.

Usage: check-app.py <Dyno.app> [--team TEAMID]. Without a team the signer and the timestamp are not checked."""
import argparse
import pathlib
import plistlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# Everything a release may run. Something new has to be added here on purpose.
EXECUTABLES = {
    "Contents/MacOS/Dyno": "com.Saryam.Dyno",
    "Contents/Helpers/DynoShortcutGuard": "com.Saryam.Dyno.DynoShortcutGuard",
    "Contents/Helpers/DynoMCP": "com.Saryam.Dyno.DynoMCP",
    "Contents/Frameworks/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter": "com.Saryam.Dyno.MediaRemoteAdapter",
}
# Switches for tests, development identifiers and folders of the Mac it was built on.
# Swift hides texts of up to 15 letters in its code; the longer “Weather smoke test failed” gives a build without DYNO_RELEASE away.
LEFTOVERS = (rb"DYNO_[A-Z_]+", rb"--weather-smoke", rb"Weather smoke", rb"/Users/[A-Za-z0-9._-]+/", rb"/private/tmp/", rb"com\.dynoapp\.(?!media\b)[A-Za-z.]+", rb"XCTest")


def executables(app):
    """Mach-O files, by content: a missing execute permission must not hide one."""
    found = set()
    for path in app.rglob("*"):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as stream:
                if stream.read(4) in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xce\xfa\xed\xfe"):
                    found.add(path.relative_to(app).as_posix())
    return found


def entitlements(path):
    data = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", path], capture_output=True).stdout
    return plistlib.loads(data) if data.strip() else {}


def problems(app, team=None):
    failures = []
    found = executables(app)
    for name in sorted(found - set(EXECUTABLES)):
        failures.append(f"Unexpected executable: {name}")
    for name in sorted(set(EXECUTABLES) - found):
        failures.append(f"Missing executable: {name}")
    for name in sorted(found & set(EXECUTABLES)):
        path = app / name
        details = subprocess.run(["codesign", "-dvv", path], capture_output=True, text=True).stderr
        if f"Identifier={EXECUTABLES[name]}\n" not in details:
            failures.append(f"{name}: expected the identifier {EXECUTABLES[name]}")
        if not re.search(r"flags=.*\bruntime\b", details):
            failures.append(f"{name}: no hardened runtime")
        if team and f"TeamIdentifier={team}\n" not in details:
            failures.append(f"{name}: not signed by team {team}")
        if team and "Authority=Developer ID Application:" not in details:
            failures.append(f"{name}: not signed with a Developer ID")
        if team and "\nTimestamp=" not in details:
            failures.append(f"{name}: no secure timestamp")
        wanted = plistlib.loads((ROOT / "packaging/Dyno.entitlements").read_bytes()) if name == "Contents/MacOS/Dyno" else {}
        if entitlements(path) != wanted:
            failures.append(f"{name}: entitlements {sorted(entitlements(path))} instead of {sorted(wanted)}")
    for path in sorted(app.rglob("*")):
        if path.is_file() and not path.is_symlink() and path.suffix not in (".icns", ".png"):
            for pattern in LEFTOVERS:
                for match in sorted(set(re.findall(pattern, path.read_bytes()))):
                    failures.append(f"{path.relative_to(app)}: contains {match.decode()}")
    return failures


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("app", type=pathlib.Path)
    parser.add_argument("--team")
    arguments = parser.parse_args()
    failures = problems(arguments.app, arguments.team)
    for failure in failures:
        print(f"- {failure}", file=sys.stderr)
    if not failures:
        print(f"Checked {len(EXECUTABLES)} executables: identity, hardened runtime, permissions and leftovers.")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
