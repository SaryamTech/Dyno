import argparse
import json
import pathlib
import plistlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CONFIG = ROOT / "packaging/release.json"
DOCUMENTS = ("TERMS.md", "PRIVACY.md", "THIRD_PARTY_NOTICES.md")


def issues(config, require_qa=True):
    failures = []
    for key in ("publisherName", "publisherCountry", "publisherState", "publisherAddress", "gstNumber", "supportEmail"):
        if not isinstance(config.get(key), str) or not config[key].strip():
            failures.append(f"Missing publisher field: {key}")
    if config.get("bundleIdentifier") != "com.Saryam.Dyno":
        failures.append("Release bundle identifier must be the confirmed com.Saryam.Dyno")
    if not re.fullmatch(r"[A-Z0-9]{10}", config.get("teamID", "")):
        failures.append("Add the real 10-character Apple Developer Team ID")
    if not re.fullmatch(r"\d+\.\d+\.\d+", config.get("version", "")):
        failures.append("Version must use major.minor.patch")
    if not re.fullmatch(r"[1-9]\d*", config.get("buildNumber", "")):
        failures.append("Build number must be a positive integer")
    for key, message in (
        ("legalReviewApproved", "Saryam must approve the terms/privacy/notices after review"),
        ("weatherUseApproved", "Verify MET Norway attribution, cache behavior and traffic compliance"),
    ):
        if config.get(key) is not True:
            failures.append(message)
    if require_qa and config.get("releaseQAApproved") is not True:
        failures.append("Complete the release installation/hardware acceptance checklist")
    if not re.fullmatch(r"[A-Za-z0-9-]+/[A-Za-z0-9._-]+", config.get("updateRepository", "")):
        failures.append("Name the public GitHub repository, as owner/name")
    news = config.get("whatsNew") or {}
    lines = news.get("lines") or []
    if news.get("version") != config.get("version") or not 1 <= len(lines) <= 3 or any(not line.strip() or len(line) > 40 for line in lines):
        failures.append("Write whatsNew for this version: one to three lines of at most 40 characters, shown after the update")
    if config.get("weatherProvider") != "metNorway":
        failures.append("Configure the approved MET Norway weather provider")
    for name in DOCUMENTS:
        path = ROOT / "legal" / name
        if not path.is_file() or f"Document version: {config.get('legalVersion')}" not in path.read_text():
            failures.append(f"Legal document missing or version mismatch: {name}")
        elif "release-review draft" in path.read_text():
            failures.append(f"Legal document is still marked as a draft: {name}")
    return failures


def prepare(app, config, public):
    legal = app / "Contents/Resources/Legal"
    legal.mkdir(parents=True, exist_ok=True)
    for name in DOCUMENTS:
        shutil.copyfile(ROOT / "legal" / name, legal / name)
    bundled = dict(config, publicRelease=public)
    (legal / "release.json").write_text(json.dumps(bundled, indent=2) + "\n")
    shutil.copy2(ROOT / "Vendor/MediaRemoteAdapter/LICENSE", legal / "MediaRemoteAdapter-LICENSE.txt")
    for name in ("AppleWeather-Dark.png", "AppleWeather-Light.png"):
        (app / "Contents/Resources/WeatherAttribution" / name).unlink(missing_ok=True)
    with (ROOT / "packaging/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if public:
        info["CFBundleIdentifier"] = config["bundleIdentifier"]
        info["CFBundleShortVersionString"] = config["version"]
        info["CFBundleVersion"] = config["buildNumber"]
    info["NSHumanReadableCopyright"] = "© 2026 Saryam Engineering Private Limited. See bundled licenses and terms."
    with (app / "Contents/Info.plist").open("wb") as stream:
        plistlib.dump(info, stream)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", type=pathlib.Path)
    parser.add_argument("--release", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--candidate", action="store_true")
    arguments = parser.parse_args()
    config = json.loads(CONFIG.read_text())
    if arguments.release or arguments.check:
        failures = issues(config, require_qa=not arguments.candidate)
        if failures:
            print("Public release is blocked:", file=sys.stderr)
            for failure in failures:
                print(f"- {failure}", file=sys.stderr)
            return 1
    if arguments.app:
        prepare(arguments.app, config, arguments.release)
    return 0


if __name__ == "__main__":
    sys.exit(main())
