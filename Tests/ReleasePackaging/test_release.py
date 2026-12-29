import importlib.util
import json
import os
import pathlib
import plistlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("prepare_release", ROOT / "scripts/prepare-release.py")
RELEASE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RELEASE)
CHECK_SPEC = importlib.util.spec_from_file_location("check_app", ROOT / "scripts/check-app.py")
CHECK = importlib.util.module_from_spec(CHECK_SPEC)
CHECK_SPEC.loader.exec_module(CHECK)


class ReleasePackagingTests(unittest.TestCase):
    def setUp(self):
        self.config = json.loads((ROOT / "packaging/release.json").read_text())

    def ready_config(self):
        return dict(self.config, teamID="TEST123456", legalReviewApproved=True, weatherUseApproved=True, releaseQAApproved=True)

    def test_missing_approvals_block_public_release(self):
        config = dict(self.config, teamID="", legalReviewApproved=False, weatherUseApproved=False, releaseQAApproved=False)
        self.assertEqual(len(RELEASE.issues(config)), 4)

    def test_reviewed_metadata_can_pass_configuration_checks(self):
        self.assertEqual(RELEASE.issues(self.ready_config()), [])

    def test_candidate_can_precede_qa_but_not_legal_or_licensing(self):
        config = dict(self.ready_config(), releaseQAApproved=False)
        self.assertEqual(RELEASE.issues(config, require_qa=False), [])
        self.assertEqual(len(RELEASE.issues(config)), 1)
        config["weatherUseApproved"] = False
        self.assertTrue(RELEASE.issues(config, require_qa=False))
        config["weatherUseApproved"] = True
        config["legalReviewApproved"] = False
        self.assertTrue(RELEASE.issues(config, require_qa=False))

    def test_every_version_says_what_is_new(self):
        ready = self.ready_config()
        for news in (None, dict(ready["whatsNew"], version="0.9.0"), dict(ready["whatsNew"], lines=[]), dict(ready["whatsNew"], lines=["x" * 41]), dict(ready["whatsNew"], lines=["a"] * 4)):
            self.assertTrue(any("whatsNew" in issue for issue in RELEASE.issues(dict(ready, whatsNew=news))), news)

    def test_case_sensitive_bundle_identifier_is_enforced(self):
        config = dict(self.ready_config(), bundleIdentifier="com.saryam.Dyno")
        self.assertTrue(any("bundle identifier" in issue for issue in RELEASE.issues(config)))

    def test_preview_is_not_mislabeled_as_public(self):
        with tempfile.TemporaryDirectory() as directory:
            app = pathlib.Path(directory) / "Dyno.app"
            RELEASE.prepare(app, self.config, False)
            bundled = json.loads((app / "Contents/Resources/Legal/release.json").read_text())
            self.assertFalse(bundled["publicRelease"])
            with (app / "Contents/Info.plist").open("rb") as stream:
                self.assertEqual(plistlib.load(stream)["CFBundleIdentifier"], "com.dynoapp.Dyno")

    def test_public_bundle_uses_confirmed_identity_and_approved_text(self):
        with tempfile.TemporaryDirectory() as directory:
            app = pathlib.Path(directory) / "Dyno.app"
            RELEASE.prepare(app, self.ready_config(), True)
            with (app / "Contents/Info.plist").open("rb") as stream:
                info = plistlib.load(stream)
            self.assertEqual(info["CFBundleIdentifier"], "com.Saryam.Dyno")
            self.assertEqual(info["CFBundleShortVersionString"], self.config["version"])
            for name in ("TERMS.md", "PRIVACY.md", "THIRD_PARTY_NOTICES.md"):
                text = (app / "Contents/Resources/Legal" / name).read_text()
                self.assertEqual(text, (ROOT / "legal" / name).read_text())
                self.assertNotIn("draft", text.lower())
            self.assertTrue(json.loads((app / "Contents/Resources/Legal/release.json").read_text())["publicRelease"])

    def test_complete_bsd_license_is_retained(self):
        license_text = " ".join((ROOT / "Vendor/MediaRemoteAdapter/LICENSE").read_text().split())
        notices = " ".join((ROOT / "legal/THIRD_PARTY_NOTICES.md").read_text().split())
        self.assertIn(license_text, notices)

    def test_publisher_and_legal_versions_are_consistent(self):
        for filename in RELEASE.DOCUMENTS:
            text = (ROOT / "legal" / filename).read_text()
            self.assertIn(self.config["supportEmail"], text)
            self.assertIn(self.config["publisherName"], text)
            self.assertIn(self.config["gstNumber"], text)
            self.assertIn(f"Document version: {self.config['legalVersion']}", text)

    def test_preflight_reports_prerequisites_with_macos_system_bash(self):
        with tempfile.TemporaryDirectory() as directory:
            security = pathlib.Path(directory) / "security"
            security.write_text("#!/bin/sh\nprintf '0 valid identities found\\n'\n")
            security.chmod(0o700)
            environment = dict(os.environ, PATH=directory + os.pathsep + os.environ["PATH"], DYNO_NOTARY_PROFILE="")
            for script in ("release.sh", "notarize.sh"):
                for arguments in (["--preflight"], ["--candidate", "--preflight"]):
                    result = subprocess.run(["/bin/bash", str(ROOT / "scripts" / script), *arguments], cwd=ROOT, env=environment, text=True, capture_output=True, timeout=15)
                    self.assertEqual(result.returncode, 1)
                    self.assertNotIn("unbound variable", result.stderr)
                    self.assertIn("Missing a valid local Developer ID Application identity", result.stderr)
                    self.assertIn("Set DYNO_NOTARY_PROFILE", result.stderr)

    def test_dmg_signature_check_consumes_full_codesign_output(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = pathlib.Path(directory)
            codesign = folder / "codesign"
            codesign.write_text(f"#!{sys.executable}\nimport os\nimport sys\nif '-dvv' in sys.argv:\n    os.write(2, b'Authority=Developer ID Application: Test\\n')\n    for index in range(100):\n        os.write(2, b'Certificate details ' * 1000 + b'\\n')\n")
            codesign.chmod(0o700)
            stapler = folder / "xcrun"
            stapler.write_text("#!/bin/sh\nprintf 'Reached stapler validation\\n'\nexit 42\n")
            stapler.chmod(0o700)
            environment = dict(os.environ, PATH=directory + os.pathsep + os.environ["PATH"])
            result = subprocess.run(["/bin/bash", str(ROOT / "scripts/package-dmg.sh"), str(folder / "Dyno.app"), str(folder / "Dyno.dmg")], cwd=ROOT, env=environment, text=True, capture_output=True, timeout=15)
            self.assertEqual(result.returncode, 42)
            self.assertIn("Reached stapler validation", result.stdout)
            self.assertNotIn("Public DMGs require", result.stderr)

    def test_installer_shows_only_dyno_and_applications(self):
        script = (ROOT / "scripts/package-dmg.sh").read_text()
        placed = [line.split('"$STAGE/')[1].split('"')[0] for line in script.splitlines() if '"$STAGE/' in line and not line.startswith("mkdir")]
        self.assertEqual([name for name in placed if not name.startswith(".")], ["Dyno.app", "Applications"])

    def test_release_check_finds_what_must_not_ship(self):
        with tempfile.TemporaryDirectory() as directory:
            app = pathlib.Path(directory) / "Dyno.app"
            for name in list(CHECK.EXECUTABLES)[:2] + ["Contents/Helpers/DynoMediaHost"]:
                (app / name).parent.mkdir(parents=True, exist_ok=True)
                (app / name).write_bytes(b"\xcf\xfa\xed\xfe" + b"DYNO_DATA_DIR /Users/someone/Dyno --weather-smoke")
            found = "\n".join(CHECK.problems(app, "TEST123456"))
            for expected in ("Unexpected executable: Contents/Helpers/DynoMediaHost", "Missing executable: Contents/Frameworks", "Contents/MacOS/Dyno: no hardened runtime",
                             "DynoShortcutGuard: not signed by team TEST123456", "no secure timestamp", "contains DYNO_DATA_DIR", "contains /Users/someone/", "contains --weather-smoke"):
                self.assertIn(expected, found)

    def test_every_entitlement_has_its_reason_in_the_plist(self):
        entitlements = plistlib.loads((ROOT / "packaging/Dyno.entitlements").read_bytes())
        info = plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())
        reasons = {
            "com.apple.security.automation.apple-events": ["NSAppleEventsUsageDescription"],
            "com.apple.security.device.audio-input": ["NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"],
            "com.apple.security.personal-information.calendars": ["NSCalendarsFullAccessUsageDescription", "NSRemindersFullAccessUsageDescription"],
        }
        self.assertEqual(set(entitlements), set(reasons))
        for keys in reasons.values():
            for key in keys:
                self.assertTrue(info[key])


if __name__ == "__main__":
    unittest.main()
