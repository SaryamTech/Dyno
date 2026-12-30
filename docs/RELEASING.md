# Releasing Dyno by Saryam

Dyno's confirmed public bundle identifier is **com.Saryam.Dyno** (case-sensitive), publisher **Saryam Engineering Private Limited**, and public support/privacy contact **support@saryam.com**. The registered address is Industrial Plot No. 11, Area III, Nagavalli Amman Koil Street, Maraimalai Nagar, Chengalpattu, Tamil Nadu 603209, India; GSTIN **33AAPCS9068L1ZJ**. The first public build is planned as a free, direct-download Apple Silicon app for macOS 14+. An App Store release is not claimed; the existing media adapter uses private APIs.

## 1. Developer ID certificate

In Xcode → Settings → Accounts, sign in with the paid developer account and choose the correct team. In Manage Certificates, use + → Developer ID Application. Apple documents the required account role as Account Holder; cloud-managed roles differ and a cloud-only certificate is not a usable local codesign identity for these scripts.

Do not select Apple Distribution or Developer ID Installer for this DMG flow. Do not revoke existing certificates to make room without understanding their users. An existing identity can instead be imported using Keychain Access; its matching private key must be present. Never store/export signing private keys into this repository.

The publisher name shown by Gatekeeper comes from Apple's enrolled certificate identity, not from the app's branding or email address. An Individual membership can show the person's legal name; showing an organization's name requires the corresponding Apple enrollment/certificate. Confirm that identity before publishing as Saryam.

Check with `security find-identity -v -p codesigning`: a valid Developer ID Application identity must appear. Put the real 10-character Team ID in packaging/release.json. If Xcode cannot create the certificate, follow Apple's developer-account CSR/certificate flow on this same Mac, so its private key remains here; see https://developer.apple.com/help/account/certificates/create-developer-id-certificates/.

### Without opening Xcode

1. Open Keychain Access. Choose Certificate Assistant → Request a Certificate From a Certificate Authority from its application menu.
2. Enter the Apple Account address of the company as the email and `Saryam Engineering Private Limited` as the common name. Leave CA Email Address blank, choose Saved to disk, and save the certificate signing request outside the project. The matching private key stays in this Mac's keychain.
3. Sign in at https://developer.apple.com/account/resources/certificates/list with the paid developer account. Choose + → Developer ID Application, then upload the `.certSigningRequest`. Creating this certificate may require the Account Holder.
4. Download the `.cer` and double-click it to install. In Keychain Access → My Certificates, expand the Developer ID Application certificate and confirm a private key appears beneath it. The downloaded certificate alone is not a signing identity.
5. Run `security find-identity -v -p codesigning` to confirm it is valid. Find the public 10-character Team ID in the developer account's Membership details and add it to `packaging/release.json`. Share only the Team ID when requesting help; never send a private key, `.p12` or password in chat.

If Keychain shows the certificate as untrusted, check its issuer and certificate chain before changing trust settings. A Developer ID Application certificate issued by Developer ID Certification Authority G2 needs Apple's intermediate certificate from https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer. Verify that intermediate chains to the macOS Apple root, then import it into the login keychain with normal system trust settings. Do not select Always Trust or install a replacement root to hide a chain error. Recheck `security find-identity -v -p codesigning`; a matching private key must also be present.

## 2. Notarization credentials

Use a dedicated notarytool Keychain profile. Apple ID authentication uses an app-specific password, not the normal Apple ID password. Create that password in the Apple Account security settings and enter it only into a secure prompt/Keychain flow. Alternatively use an authorized App Store Connect API key handled outside the repository. The build never embeds Apple credentials or a signing private key.

Configure the profile using `xcrun notarytool store-credentials Dyno-Notary --apple-id YOUR_APPLE_ACCOUNT --team-id YOUR_TEAM_ID` and enter its password interactively on the Mac. Do not paste it into a chat or commit it. Then set DYNO_NOTARY_PROFILE=Dyno-Notary and DYNO_SIGN_IDENTITY to the exact Developer ID Application name shown by security find-identity.

## 3. Publisher review and licensing

Review the three legal documents and record who approved them. The terms include a free-software EULA; the Privacy Notice is based on implemented data flows, and third-party notices include the BSD license and weather attribution. These drafts need publisher/jurisdiction-appropriate legal review; they are not a guarantee that every legal duty is satisfied.

In packaging/release.json, approve legalReviewApproved only after review, weatherUseApproved only after verifying MET Norway attribution, service compliance and the actual distribution's aggregate traffic, and releaseQAApproved only after the hardware/install checklist. The migration itself does not set any release approval.

Weather uses MET Norway's Locationforecast compact API: https://api.met.no/weatherapi/locationforecast/2.0/compact. Its data is licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), permitting commercial use with attribution; see https://api.met.no/doc/License and the service terms/privacy information at https://api.met.no/doc/TermsOfService. Confirm the packaged app visibly credits MET Norway, links the license and discloses Dyno's unit conversions, grouped forecast samples/daily sampled ranges and own condition illustrations. No Yr icons are used. Apple MapKit provides search and CLGeocoder resolves a missing place time zone; there is no Saryam weather server or embedded weather API key.

MET Norway's limit is 20 requests per second per application across all installations. Assess expected aggregate traffic and agree with MET Norway before exceeding it. Expanded-only automatic refresh, manual/add/select fetches, four-decimal coordinate truncation, an identifying User-Agent, persistent `Expires` caching, `Last-Modified`/`If-Modified-Since` revalidation and `Retry-After` backoff reduce requests; they do not enforce a fleet-wide limit. Confirm the Privacy Notice covers direct coordinate/IP/request-metadata exposure, provider logs in Oslo and the app's `~/Library/Application Support/Dyno/WeatherHTTP/` cache. Run `./scripts/weather-smoke.sh` on a development build of the same commit; the release app no longer contains that switch. Check weather and the outstanding QA items by hand on the actual candidate before approval.

Public first launch requires terms agreement/privacy acknowledgment. Only the version/time are stored locally. Changing the legal version requires re-acceptance. Development builds remain plainly labeled previews and do not manufacture acceptance of drafts.

## 4. Production pipeline

First build a signed/notarized QA candidate using `bash scripts/release.sh --candidate --preflight`, then `bash scripts/release.sh --candidate`. Candidate mode allows hardware QA to remain pending but still requires the actual certificate/Team ID, notarization profile, approved legal text and weather licensing. It produces explicitly named RC artifacts under dist/candidates/ and is not a public release. Test that candidate before approving releaseQAApproved.

For the final build, run `bash scripts/release.sh --preflight`. It must not report missing identities, Team ID, credentials profile, or approvals. Then run `bash scripts/release.sh` with the two environment variables above and a fresh build number.

The script runs tests; builds a separate release app without the switches for tests without overwriting the running development app; signs nested code before the app using Developer ID/hardened runtime/timestamps; runs `scripts/check-app.py` (below); submits the app to Apple; staples and verifies it; creates a DMG that shows only Dyno and the Applications folder; signs/notarizes/staples the DMG; assesses both with Gatekeeper; and writes checksums/metadata. Apple rejection stops the pipeline. Do not treat a submitted, rejected, or ad-hoc-signed artifact as a final release.

Artifacts live in dist/releases/VERSION-BUILD/. Existing version/build output is not overwritten. If a run stops before the end, its folder stays: keep it for the record and increase buildNumber, or remove that folder yourself. Increase buildNumber for a new candidate. Keep notarization JSON reports and the release manifest. Share only the final DMG or stapled-app distribution ZIP, not the pre-stapling submission ZIP.

### What is in the app

`scripts/check-app.py` stops the release if the app holds any other executable, if one of them lacks the hardened runtime, the right identifier, the team's Developer ID signature or a secure timestamp, if the entitlements differ from the file in `packaging/`, or if test switches, development identifiers or paths of the building Mac are left in it.

| Executable | Identifier | Entitlements |
|---|---|---|
| `Contents/MacOS/Dyno` | `com.Saryam.Dyno` | the three below |
| `Contents/Helpers/DynoShortcutGuard` | `com.Saryam.Dyno.DynoShortcutGuard` | none |
| `Contents/Frameworks/MediaRemoteAdapter.framework` | `com.Saryam.Dyno.MediaRemoteAdapter` | none |

`mediaremote-adapter.pl` and `extension-runtime.js` are resources, covered by the app's seal. The development build has one more helper, `DynoMediaHost`.

| Entitlement | Needed for |
|---|---|
| `com.apple.security.automation.apple-events` | YouTube in Safari or Chrome, and launcher commands that ask Finder or System Events |
| `com.apple.security.device.audio-input` | Dictation |
| `com.apple.security.personal-information.calendars` | Calendar events. Without it macOS denies the request of an app with the hardened runtime and shows no question. Version 1.0.0 did not have it |

Extensions run in JavaScriptCore without a just-in-time compiler, so no entitlement for that is needed. The app-level cases pass with the hardened runtime and exactly these entitlements. No provisioning profile is needed: none of the three is a restricted entitlement.

Development builds use the hardened runtime too, so that a missing entitlement is noticed early.

### Every update

In `packaging/release.json`, raise `buildNumber`, raise `version` for a public update, and write `whatsNew` for that version: one to three short lines. After the update Dyno opens its splash once with those lines; the check stops a release whose lines belong to another version. Publish it on GitHub as a release with the tag `v` and the version, such as `v1.2.0`: older copies ask for the latest release once a day and compare that number with their own. Drafts and pre-releases are not announced. Update `version` and `sha256` in `SaryamTech/homebrew-tap` (`Casks/dyno.rb`) to match the new DMG checksum in `SHA256SUMS.txt`. Change `legalVersion` only when the documents change, because everyone then has to accept them again. Settings and data are outside the app and stay. Keep the bundle identifier and the signing team, or macOS treats Dyno as another app and its permissions and saved keys are lost.

### Updating from 1.0.0

Version 1.1.0 keeps the identifier, team and data folder, so data, permissions and the login item carry over. The clipboard history is off and the launcher opens with Command-Space. The new terms are shown once, in the welcome window. Quit the old version before replacing it. A development build (`com.dynoapp.Dyno`) uses the same data folder but has its own permissions and login item: quit it and switch off its launch at login first. macOS asks once before the release may read a key for an AI service that a development build saved.

## 5. Installation and acceptance

Test the DMG as a quarantined real browser download on a clean supported Mac/user. Drag Dyno into Applications, eject the disk, launch from Applications, verify publisher/Gatekeeper, read the terms in the welcome window, and confirm acceptance only records after the checkbox. The installer window shows only Dyno, an arrow and Applications; its layout is written with two pinned Python packages (`packaging/dmg/requirements.txt`), which `package-dmg.sh` downloads into `.build` once. Test media, timers/sleep, permissions, accent color persistence, launch at login, fullscreen and physical notch geometry. No Dock icon is expected: Dyno is a menu-bar app. Check Settings → About & legal and the support address. Test upgrades without losing data and uninstall without silently deleting user data. Never instruct users to disable Gatekeeper or strip quarantine.

macOS installed app icons are static ICNS. The original sideways dinosaur mark is exported as PNG/SVG, with a GIF/animated SVG variant, and animates natively in Dyno's welcome/About screens with Reduce Motion support. It is an original vector asset, not an AI-generated raster image or copied browser mascot. Trademark clearance is still a publisher review item.

## Development installer preview

For local installer-layout review only: build the packaged development app and run `bash scripts/package-dmg.sh --preview "$PWD/dist/Dyno.app" "$PWD/dist/Dyno-DEVELOPMENT-PREVIEW.dmg"`. It is explicitly labeled, not public-signed/notarized, and is not a distributable production release. This command never substitutes for the production pipeline.

## Validated candidate

On November 19, 2026, version 1.0.0 build 2 completed the signed/notarized candidate pipeline under `dist/candidates/1.0.0-2/`. Apple accepted both the app and DMG; tickets are stapled and Gatekeeper accepts both as Notarized Developer ID. The mounted installer's identity, legal contents, Applications shortcut and checksums were verified. The notarization credentials are stored in the local `Dyno-Notary` Keychain profile, with no password in the repository. Build 1 stopped before submission due to a signature-output SIGPIPE check that is now fixed and covered by a regression test; do not distribute that incomplete attempt. Candidate build 2 still needs the interactive installation/hardware acceptance checks in `docs/QA.md` before public release approval.
