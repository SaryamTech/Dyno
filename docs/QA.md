# Hardware acceptance checklist

## This version (launcher and dashboard), 29 December 2026

Checked on the MacBook Pro (M3 Pro, macOS 26.3.1) with `./scripts/test.sh`:

- [x] 179 core cases, 72 app cases (launcher, Spotlight's shortcut, clipboard, scripts, sync, extensions, file search, text recognition), 10 browser bridge, 9 media and settings, 12 packaging, 3 weather transport.
- [x] A copy of a real Dyno 1.0 `state.json` decodes with nothing lost; only the new launcher settings are added.
- [x] The European Central Bank's live file downloads and converts correctly.
- [x] Every main screen was drawn in light and dark with made-up content and looked at: [screenshots](screenshots).
- [x] The built app starts with separate data, opens the launcher through its shortcut event, and its media helper ends with it.
- [x] Idle and launcher times are in [PERFORMANCE.md](PERFORMANCE.md).
- [x] **Blue bar.** Checked in live windows on 29 December 2026 with keyboard navigation on: Tab was pressed at least 20 times on each of the nine tabs, 205 pictures in all. No bar and nothing else in the system's blue appeared, and every outline was whole. The walk through Settings ended before the last cards; the rest of that page was walked with the display locked.
- [ ] **Tab after a click.** After a click on an island tab nothing is outlined, the first Tab reaches the header and the next one the page. App cases check it with key and mouse events in a real window; not yet seen on an unlocked display.
- [ ] **Clicks beside the island.** While the island opens and closes, click just outside its shape: the app below must get the click. This could not be checked with a locked display.
- [ ] **Frames on an awake display.** Leave the Mac alone and run `bash scripts/measure.sh frames`. It opens and closes both windows and counts the refreshes that were missed.

- [ ] **Keyboard between island and launcher.** With the island open, choose Launcher settings and flip a switch: the launcher stays, the island is closed. Close the island or the launcher while another app is in front: typing goes to that app. Start Dyno while another app is in front and keep typing: nothing gets lost. Up to `324a731` the closed island took the keyboard from the app in front at the start, until something else was chosen; now it cannot have it, which app cases and AppKit's own search for a window in the built app confirm with the display locked.
- [x] **Release build, without Apple's signature.** The release variant of 1.1.0 passes `scripts/check-app.py` with a local signature. With the hardened runtime it opened a 1.0 data file with nothing lost, ran its media helper, and the shortcut helper worked after a forced quit. The app cases pass with the hardened runtime and the release entitlements, extensions included.
- [ ] **Calendar and dictation in the signed release.** Connect Calendar and Reminders and dictate once: macOS must ask, and it must work after allowing it. Ad-hoc builds without the hardened runtime could not show a missing entitlement.
- [x] **Spotlight's shortcut, state.** A packaged copy with Option-Command-Space switched only that shortcut off in the real window server. It was back on after a normal quit, `kill`, a forced quit and a crash; with two copies after the last one; and after copy and helper were killed together, once Dyno had started and quit again. A killed helper was replaced. The saved keyboard settings were the same before and after.
- [ ] **Spotlight's shortcut, keys.** With Command-Space for the launcher: Dyno opens and Spotlight does not. Quit Dyno: Spotlight opens again. Also after sleep, after switching users and after logging in again.
- [ ] **Full-screen apps.** With “Hide over fullscreen windows” on, enter and leave full screen in Safari and in a game or presentation that covers the screen itself.
- [ ] **Menus and colour panel.** Open a menu in the settings with Space and the down arrow, choose with Return. Choose a colour; the panel stays in front of the island.

### Launcher, with permissions, by hand

- [ ] Command–Space opens and closes the launcher over other apps, fullscreen apps and on a second display. Typing works at once and the app behind keeps its focus after closing.
- [ ] Dictate, paste, window tiles, window switching, menu search, snippet keywords: the permission is asked only then, and the command works after allowing it.
- [ ] Snippets expand in TextEdit, a browser and a terminal; not in password fields; with an input method for another language.
- [ ] Pasting puts the previous clipboard back.
- [ ] Copy a password from your password manager: it must not appear in the history.
- [ ] Copy text from the screen: Escape cancels, and the text is copied after allowing Screen Recording.
- [ ] Lock, sleep, displays off, light and dark mode, eject. Restart, shut down, log out, empty Trash and quit all apps ask first; Escape cancels.
- [ ] Uninstall an app you no longer need: check the list, confirm, look in the Trash.
- [ ] AI with your own key and with a local server: streaming, stopping, a wrong key, no network.
- [ ] Sync between two Macs through one folder; export and import.
- [ ] Join a meeting from the launcher and from the dashboard.
- [ ] A published extension you use: does it load, and are missing features explained?
- [ ] VoiceOver speaks title, kind and position as the arrow keys move, and reads the action drawer, messages, confirmations and every settings control with its name and value. Reduce Motion removes movement.
- [ ] CPU, memory and storage on the dashboard agree with Activity Monitor and System Settings within a few percent.

## Dyno 1.0 checks

These were made for the 1.0 candidate and have not been repeated for this version.

- [x] Real system adapter detects a temporary silent Now Playing fixture and successfully sends play/pause and seek on this Mac. Run explicitly with `bash scripts/system-media-smoke.sh` after building; it skips if existing system media is present rather than replacing the user's source.
- [x] Ten browser bridge integration cases exercise the real native helper protocol and mocked extension runtime/content, including opt-in gating, heartbeat expiry, framing limits, command expiry/acknowledgement, playing-source selection and iframe routing. Tests require Node.js in addition to the Swift compiler.
- [x] Offline regression suite passes for the MET Norway migration: forecast units, missing feels-like/probability fields, time zones, condition mapping/daylight and HTTP policy; three isolated transport cases cover persistent `Expires` reuse, `If-Modified-Since`/304 and persisted `Retry-After` after 429. Verified with `./scripts/test.sh` on November 19, 2026; this is not live-service or hardware validation.
- [x] The rebuilt packaged app passes `./scripts/weather-smoke.sh`: Apple Maps found London and MET Norway returned 48 hourly records and five daily records with attribution.
- [x] Optimized arm64 executable compiles using compatible installed macOS SDK.
- [x] App metadata / privacy manifests pass `plutil` validation.
- [x] Local app signature passes strict `codesign` verification.
- [x] Updated development DMG passes `hdiutil verify`. Its read-only mounted contents contain the current app/legal notices, Applications shortcut, company/GST installation guide and explicit non-public preview marker; the mounted app passes strict deep signature verification. This is an ad-hoc development signature, not Developer ID notarization or a clean-Mac installation test.
- [x] Packaged app launches and remains running in a local smoke test.
- [x] Offscreen native snapshots render glance, media, focus, timers, weather and settings in both appearances using isolated fixtures; timer picker label and common panel size inspected. This does not validate live animation or trackpad feel.
- [ ] Full interactive visual/UI automation: native computer-use backend failed to connect, so no visual result is claimed.
- [x] Candidate 1.0.0 build 2 is Developer ID signed with hardened runtime and Apple's timestamp; strict nested-code verification reports bundle `com.Saryam.Dyno` / Team `4WJYCX9MV7`. Apple's verified Developer ID G2 intermediate was installed with default trust to repair the missing certificate chain.
- [x] Apple accepted both candidate submissions on November 19, 2026: app `6a885c98-621a-479e-b5c2-d2d156a398c9` and DMG `05fb555a-01ff-4d19-ac12-0d6a60e7b6dc`. Both tickets are stapled/validated and Gatekeeper reports Notarized Developer ID. The read-only mounted DMG's app also passes signature/ticket/Gatekeeper checks; identity, current approved-text legal documents, candidate marker, Applications shortcut and artifact checksums were verified.
- [x] The signed candidate passes live Apple Maps/MET Norway weather smoke checks. Its system-media adapter successfully reads the existing Now Playing source; command-fixture testing was skipped to leave the user's active media untouched.
- [ ] Clean-Mac downloaded-installer/Gatekeeper acceptance and interactive first-launch/integration testing on the supported Macs remain pending. Local Gatekeeper verification does not substitute for those checks.
- [x] Publisher supplied its legal entity/address/GST and approved the reviewed legal documents. Metadata records that approval and the selected MET Norway provider; this is publisher approval, not a claim of lawyer review.
- [ ] Confirm anticipated public rollout stays within MET Norway's aggregate limit and complete hardware/install acceptance before releaseQAApproved. Agree with MET Norway before exceeding 20 requests/second per application across all installations; local caching cannot enforce a fleet-wide limit.
- [ ] First public launch: no optional media/weather/calendar activity before terms agreement. Read/close each legal sheet with Done/Escape, return without losing the agreement UI, accept once, restart, and re-present when legal version changes. Public app launched from a disk image directs installation first.

## Repeat on M1 iMac, M2 Air and M3 Pro

- [ ] Onboarding appears without unrelated permission prompts; core timers work offline.
- [ ] Hover reveals affordance without opening; click opens; click/shortcut closes; Escape and click-away behave correctly.
- [ ] Compact hover entry/exit feels smooth at 0.44 seconds; rapid pointer entry/exit and Reduce Motion remain responsive.
- [ ] On hover, idle source/playback icons and timer labels scale with the visible height and remain vertically centered. Check both directions and rapid reversal, with and without a notch; glyphs and playback targets must not enter the physical notch. Expanded tabs retain their existing icon sizes.
- [ ] Without loading any extension, play media in Zen and native Music; confirm Dyno follows the macOS Now Playing source. Test pause/play/next/rewind/seek, live streams, switching players, paused sources, no media, detection pause/resume, and quitting/relaunching. Actual browser/player compatibility remains manual QA.
- [ ] No outer outline or window shadow in either appearance. Idle has no arrow; its thicker body grows wider and taller on hover while staying top-anchored. Check enlarged text at each display scaling.
- [ ] Settings → Appearance: System follows macOS; Light/Dark override it and persist. Neutral surfaces stay legible while the chosen accent appears consistently in every tab, native controls, focus charts, weather, progress and idle playback.
- [ ] Select each accent preset; selection checkmark and hex value update. Choose an custom colour with the native picker, including RGB/hex entry, and verify live updates without closing the picker. Switch appearance, restart Dyno and confirm the saved choice; Reset to red restores the default. Test very light/dark colours for readable contrast.
- [ ] Hover over the expanded player for at least 15 seconds: playback buttons, scrubber, tooltip and source row do not blink or alternate disabled/enabled during background updates. Explicit commands still have busy feedback.
- [ ] Idle play/pause displays the action consistently with the expanded player. Clicking it controls media without opening the island; clicking the rest of the header still expands it. Test external play/pause changes and clicks during an update.
- [ ] Click each tab's icon, blank padding and cell edges with Dyno inactive; the first click selects the tab. Hover labels and accessibility names identify the icon-only tabs.
- [ ] The dashboard has no marketing heading. Sliders opens all original controls; Back returns to the dashboard.
- [ ] Each icon tab has a hover label and selects across its full cell. Switching any tab, including Settings, preserves exactly the same outer frame. Timer mode has no stray visible “Mode” label.
- [ ] Control–Option–D reveals over a fullscreen app without leaving its Space; repeat keeps it open. Control–Option–Space toggles; test fullscreen on each display and after changing Spaces.
- [ ] Notch is not covered by content; iMac is floating; menu-bar and compact hit areas are correct.
- [ ] Mid-animation clicks remain responsive; Reduce Motion avoids resizing animation; no clipped text or scroll-jumps.
- [ ] Unplug/replug external displays; switch resolutions/scaling and Spaces; fullscreen suppression and manual reveal work.
- [ ] Test two-finger horizontal scrolling and swipe events inside the island: one tab per gesture, hidden tabs skipped, direction consistent, no changes from vertical scrolling, momentum, slider drags or gestures in other windows.
- [ ] YouTube Safari and Chrome: permissions denied/allowed, JS disabled/enabled, multiple tabs, pause/play/next/rewind/seek, live videos, Shorts, YouTube Music, browser quit and reconnect.
- [ ] Multiple timers complete independently; pause/restart/delete; quit/relaunch; sleep/wake after expiry; no duplicate sound or phantom focus sessions.
- [ ] Focus: four completed sessions produce long break; skipped work does not count; auto-start toggles; changed durations next phase/restart; charts and CSV reflect actual history.
- [ ] Metronome starts only during work, pauses when paused, respects BPM; no recording permission is requested.
- [ ] Optional break screen starts/pauses/skips, escapes, does not lock the user out, and closes when focus resumes.
- [ ] Calendar/Reminders denied/allowed/revoked; join only intended meeting links; complete a disposable test reminder.
- [ ] Enable calendar logging deliberately; a disposable completed session produces exactly one event in the default writable calendar; no old history is uploaded; disabling stops future writes.
- [ ] Search multiple places through Apple MapKit, switch/remove them, change units and verify selected-place time zones, including CLGeocoder fallback when no time zone is saved. No GPS permission prompt is expected. Confirm old-provider cached forecasts are not displayed as MET Norway data.
- [ ] Verify automatic refresh occurs only while expanded for the selected place with a forecast over 15 minutes old; no periodic forecast requests while collapsed. Exercise manual refresh, add/select, rapid switching and restart; fresh HTTP cache entries must avoid network requests.
- [ ] Disconnect/reconnect the network: retain the last MET Norway forecast, show the refresh error/last-saved message and recover after retry. Inspect the real requests for four-decimal coordinate truncation, the identifying Dyno/version and support-contact User-Agent, no embedded API key and no Saryam weather endpoint.
- [ ] Verify `WeatherHTTP` disk reuse and expired-entry conditional revalidation on the packaged app. Use controlled responses for HTTP 503 and date-form `Retry-After`, concurrent-request deduplication and malformed/oversized responses; existing isolated cases cover 429, numeric backoff and 304. Do not load-test the public API. Removing a place clears its state forecast but HTTP files remain until separately deleted.
- [ ] Check visible MET Norway and CC BY 4.0 links, provider update time and selected-place time zone. Compare °C/°F and wind units, sampled/partial-day ranges, day/night symbols and precipitation amounts with 1h/6h periods. Missing feels-like/chance fields must not appear as invented readings or probabilities. Confirm own illustrations and no Yr icons.
- [ ] Compare weather animation examples for clear day/night, cloud, rain, snow, fog, storm; Reduce Motion shows static scenes.
- [ ] Test volume and input mute on built-in audio, headphones, USB audio and external monitors; unsupported hardware is labeled accurately.
- [ ] Enable/deny Bluetooth enumeration; test connection/disconnection. No battery values are fabricated.
- [ ] Import files and a large folder while interacting; original files remain intact; drag out, share, reveal and remove shelf copies.
- [ ] Notes/tasks persist after restart; corrupted state is preserved, not silently overwritten.
- [ ] Install into Applications, enable/disable launch at login, restart the Mac, verify no duplicate instances.
- [ ] Check Activity Monitor at idle and while animations run; verify no unexpected network traffic, permissions or telemetry.
- [ ] VoiceOver, keyboard navigation, contrast, text clipping and motor-accessibility review.
