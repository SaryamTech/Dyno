# Dyno

A native macOS app in two parts that share one set of settings, one look and one data folder:

- **The island** at the top of the screen shows what is happening: media, CPU and memory, the next meeting, timers, focus, weather, files, notes and recent clipboard items.
- **The launcher** does things for you from the keyboard: open apps and files, calculate, paste snippets, arrange windows, run commands and scripts, ask an AI model and more.

Written in Swift with SwiftUI and AppKit, without third-party Swift packages. macOS 14 or newer on Apple Silicon.

![The launcher](docs/screenshots/launcher-glass-dark.png)
![The island's dashboard](docs/screenshots/island-glass-dark.png)

## Download

Get the newest **Dyno DMG** from [Releases](https://github.com/SaryamTech/Dyno/releases/latest), open it and drag Dyno onto Applications. It is signed by Saryam Engineering Private Limited and notarized by Apple.

To update, quit Dyno, drag the new version onto Applications and choose Replace. Your settings, notes and permissions stay. Dyno looks for a new version once a day and tells you; you can switch that off in Settings → Updates.

[FEATURES.md](docs/FEATURES.md) says what works, what is limited and what has not been tested yet.

## Build and run

```sh
./scripts/build.sh
open dist/Dyno.app
```

The script compiles a real `.app`, generates its icon, includes privacy descriptions and applies an ad-hoc signature for local development. Quit Dyno before rebuilding. This compiler-based path does not require SwiftPM or a working Xcode IDE, only matching macOS Command Line Tools.

The app is a menu-bar utility, not a Dock app.

### Launcher

**Command–Space** opens the launcher. Change it in the launcher settings. macOS does not tell an app when another app already uses a shortcut, so pick another one if it does not respond.

That is Spotlight's shortcut too. Spotlight does not answer to it while Dyno runs, and gets it back when Dyno quits. One switch, on the last page of the welcome and in the launcher settings, leaves it to Spotlight; the launcher then opens with **Option–Shift–Space**. On a Mac where macOS does not let Dyno quiet Spotlight, Dyno uses Option–Shift–Space by itself. Only the shortcut is affected: Spotlight's index, menu bar icon and settings stay as they are. If you switched the shortcut off yourself, Dyno leaves it off.

| Key | What it does |
|---|---|
| Type | Search apps, commands, snippets, quicklinks, scripts and extensions; or enter a calculation such as `18% of 2400`, `5 km in miles`, `120 usd in inr`, `timer 10 tea` |
| ↑ ↓, Control–N/P | Move the selection; one click runs a row |
| Return, Command–Return | First and second action. A question before something is deleted needs Command–Return |
| Command–K | All actions of the selected row, with their shortcuts |
| Command–1 … 9 | Run a row directly; hold Command to see the numbers |
| Tab, Shift–Tab | Move between All, Apps, Files, Clipboard, Snippets, Emoji, Windows and Ask |
| Escape | Close the drawer, clear the text, go back, then close |
| Command–comma | Launcher settings |
| Command–Q, Command–W | Close the launcher; on an open app, Command–Q quits that app |

If you look at another window, the launcher keeps its page for 90 seconds. A form you have changed stays until you save or discard it, or until Dyno quits.

Command–K on a command also sets its alias, its own shortcut, whether it is a favourite, and whether it is offered for any text you type.

### Island

Click the island or menu-bar capsule to open it. Hover widens and thickens the compact island without opening it. **Control–Option–Space** toggles it; **Control–Option–D** always reveals it, including over fullscreen apps without activating Dyno or switching to Desktop. The shortcuts target the front application's display, falling back to the pointer display. **Escape** and clicks in other apps collapse it. Right-click the menu-bar capsule for navigation and Quit. Trackpad swipe events over the island cycle sections, subject to macOS gesture configuration. Each tab's entire cell is clickable, including its padding.

On notched MacBooks, the island reserves the physical notch and anchors to its top edge. On iMacs, external displays, or when Floating is enabled, it appears below the top edge. Select a display in Settings; hot-plugging falls back to an available screen. “Follow pointer display” follows the pointer when changing applications, not continuously while moving the mouse.

Every expanded tab uses the same 560 × 500-point frame, clamped to the available display, so switching sections never resizes the island. The first page is a dashboard: playback, the next meeting, CPU and memory with a one-minute history, storage, network, battery, the next timer or focus session, and weather. It samples the system only while it is visible. The sliders button opens the full controls, reminders, devices and shortcuts; the first tab leads back to the dashboard. Icon tabs run along the bottom (hover for labels); each full cell remains clickable. Two-finger horizontal swipes inside the expanded island cycle visible tabs once per gesture; vertical scrolling, playback scrubbing and momentum do not repeatedly change tabs. The island has no outer stroke or window shadow. Idle height is at least 44 points; hover adds 24 points of width and 6 points of height. Compact icons and clock labels scale and recenter from the actual header bounds throughout growth and retreat, rather than snapping to the hover flag. Left/right icons have mirrored centers and notch-safe spacing. No arrow is shown while idle. Existing System/Light/Dark choices and fullscreen shortcuts are unchanged.

The shape and its content move with one curve of about a third of a second, on hover, opening and closing. Reduce Motion removes the movement.

With keyboard navigation on, Tab goes through the page, then the tab bar, then the header. The focused control shows an outline in the accent colour and scrolls into view. Tab also leaves the notes; Option–Tab types a tab.

The palette keeps neutral surfaces with a coordinated accent colour for navigation, graphs, charts and the main button of a page. Battery, storage and memory stay neutral and turn orange or red, with a symbol, only when something is wrong. In **Settings → Look & feel → Accent colour**, choose one of seven presets or **Custom** for the macOS colour picker. Changes apply immediately and save automatically; **Reset to red** appears for any other colour and restores the default. The saved choice is preserved exactly, with its displayed shade adjusted for readable contrast in Light and Dark and black/white labels on filled buttons.

In idle mode, the right-hand media button offers Pause while playing and Play while paused; it controls playback without expanding the island. Background media updates do not disable or dim controls, show loading spinners, or block playback clicks. In-flight pre-command snapshots are discarded rather than restoring an old playback state.

You can also open `Package.swift` in a healthy Xcode installation for source navigation and run `swift test` with a matched toolchain. **Launch the packaged app, not `swift run`**: macOS permissions and notifications require proper bundle metadata.

### Toolchain

The scripts test the default SDK first and fall back to an installed one that matches the compiler. They do not change `xcode-select`.

To select a particular compatible SDK explicitly:

```sh
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/build.sh
```

## Features

**Island**

- Dashboard, media controls for whatever macOS reports as playing, optional Safari and Chrome YouTube control.
- Timers, a configurable focus rhythm with history and CSV export, stopwatch with laps, metronome, break screen.
- Weather for several places, file shelf, notes and tasks, reminders, recent clipboard items.
- System, light and dark appearance, seven accent colours or your own, display choice, fullscreen handling, launch at login, Reduce Motion.

**Launcher**

- Apps with fuzzy search that learns what you use, files through Spotlight, emoji and symbols, system commands, macOS settings pages.
- Calculator with percentages, units and currency conversion.
- Clipboard history, snippets with keywords and placeholders, quicklinks.
- Window tiles, saved layouts, window switching, search in the menus of the app in front.
- Script commands, aliases, favourites, a shortcut for any command.
- AI chat and AI commands with your own key or a local model, on-device dictation, text recognition in screenshots and on the screen.
- Upcoming events with meeting links, search in notes and tasks, an uninstaller that moves files to the Trash.
- Sync through a folder you choose, export and import.
- Extensions in a common launcher format, from a folder on disk. Off by default, and only part of the API works: see [EXTENSIONS.md](docs/EXTENSIONS.md).

### Timer semantics

Timers use persisted wall-clock deadlines. Sleep and quitting do not pause them. macOS delivers already-scheduled notifications when allowed; **Dyno does not wake a sleeping Mac** or run while quit. There are up to 60 simultaneously scheduled completion notifications (nearest deadlines first).

A focus deadline missed during sleep or quitting completes once when the app resumes. The next phase then starts at resume time if automatic transition is enabled. Dyno does not fabricate sessions that could have elapsed unattended. Skips do not count as completed work. Restart applies changed durations immediately; otherwise changes apply next phase. Stopwatch laps are cumulative elapsed times.

Calendar logging represents a session's completed focus duration ending at its deadline; it is not a detailed pause-by-pause activity timeline.

## Permissions and integrations

System media detection starts automatically and can be paused in Media. Everything else is optional, and Dyno asks for a permission only when you first use the feature that needs it.

- **Accessibility** (one permission): pasting into other apps, snippet keywords, arranging and switching windows, searching menus and reading the selected text. Without it, Dyno copies instead of pasting where it can, and says what is missing elsewhere.
- **Microphone and Speech Recognition:** dictation only. Recognition runs on this Mac; if your language has no on-device model, dictation stops with a message instead of using a server.
- **Screen Recording:** only for “Copy text from the screen”.
- **Automation (Finder, System Events):** only for commands such as Empty Trash, Restart and switching light or dark mode.
- **Folders:** macOS may ask when you preview a file or choose a folder for screenshots, scripts, sync or extensions.
- **Notifications:** enable in Dyno Settings. If denied, use macOS notification settings. In-app completion messages still work.
- **Safari/Chrome YouTube:** open a video in your selected browser, then click Connect. macOS may request Automation access. In Safari's Develop menu / Chrome's View → Developer menu, manually enable **Allow JavaScript from Apple Events** if required. Dyno never silently changes browser security settings. This grants automation broader capability than just YouTube; enable only if comfortable with that trade-off. Errors are shown in the Media tab. The first matching tab is controlled; these adapters require no extension or private media framework.
- **System Now Playing (default):** automatically follows the source selected by macOS. Start playback in Zen, Safari, Chrome, Music or another compatible player; no manual browser setup in Dyno. Only players that publish system media metadata are visible. Dyno listens for changes instead of asking again and again. Media → Pause detection stops listening; Resume detection starts it again. Next/seek/rewind support depends on the player; live streams do not show a fake seek timeline. The current source is rechecked before sending a command.
- **Calendar / Reminders:** connect explicitly from Overview. Full access is requested via EventKit. Optional calendar logging must be separately enabled in Settings; it writes a new event for future completed work sessions to your writable default calendar. It does not export old history. Disabling it stops future logging but does not delete existing events.
- **Bluetooth:** device enumeration is opt-in. Only connected paired device names are displayed; AirPods battery and switching are not claimed.
- **Audio:** output volume / input mute depend on device-level CoreAudio support. Unsupported devices are labeled, not simulated. Input mute is a device control, not an application-specific microphone permission/revocation.
- **Weather:** place searches use Apple MapKit; CLGeocoder reverse geocoding resolves the selected place's time zone when it is missing. Forecasts come directly from [MET Norway Locationforecast compact](https://api.met.no/weatherapi/locationforecast/2.0/compact), with queried coordinates truncated toward zero to four decimal places. No Saryam weather server, account, API key or GPS permission is needed. Automatic refresh checks only the selected place while the island is expanded, when its saved forecast is over 15 minutes old; manual refresh and adding/selecting a place also request a forecast, subject to HTTP caching and provider backoff. Times use the selected place's time zone. Day/night symbols use MET Norway's symbol suffix where available, with a coordinate/time-based solar estimate otherwise. Unavailable feels-like temperature and precipitation probability are omitted; available precipitation amounts show their forecast period. Five-day temperature ranges are calculated from available forecast samples, which may cover only part of a day.
- **Fullscreen:** suppression is a window-geometry heuristic and can treat borderless maximized windows as fullscreen. It does not request screen recording or read window titles. Opening Dyno explicitly temporarily overrides suppression.
- **Login:** install in `/Applications` before enabling launch at login. Unsigned/ad-hoc builds and local approval policy can affect registration.

### System media implementation and limits

The bundled [MediaRemote Adapter](Vendor/MediaRemoteAdapter/PROVENANCE.md), pinned and built from source under its BSD license, uses Apple's **private MediaRemote framework through the system Perl executable**. It is not an Apple-supported API; future macOS changes may break it, and App Store eligibility is not claimed. It does not record audio, request Accessibility/Screen Recording permission, modify browser settings or install an extension. Metadata is read locally without artwork, kept in memory and never sent to a server or saved to the state file. If a player does not appear in macOS Now Playing, Dyno cannot invent its title or control it through this source.

Safari/Chrome Apple Events adapters remain available as manual YouTube fallbacks: pause system detection, select the browser and Connect. The previous Zen extension is no longer used by the app; old bridge heartbeats are cleared on launch. If previously installed, remove the temporary add-on in Zen. You may also delete `~/Library/Application Support/Mozilla/NativeMessagingHosts/com.dynoapp.media.json` and `~/Library/Application Support/Dyno/ZenExtension/` to remove the old registration/files.

## Data and privacy

No telemetry, analytics or account service. State lives at:

```text
~/Library/Application Support/Dyno/state.json
~/Library/Application Support/Dyno/Shelf/
~/Library/Application Support/Dyno/WeatherHTTP/
~/Library/Application Support/Dyno/Launcher/      snippets, quicklinks, layouts, usage, exchange rates, recognised text
~/Library/Application Support/Dyno/Clipboard/     clipboard history and copied images
~/Library/Application Support/Dyno/Extensions/    what extensions store
~/Library/Application Support/com.Saryam.Dyno.shortcuts/   which Spotlight shortcuts are off because of Dyno
```

Launcher and privacy:

- **Clipboard history is off until you turn it on.** It stays on this Mac, in its own folder that only your user account can read, and is not encrypted. Items that apps mark as concealed or transient are skipped, and so are copies from password managers and from any app you add. The default limits are 200 items, 30 days, 5 MB per item and 500 MB in total; the settings show the space used. You can pause it and clear it at any time.
- **Snippet keywords** need Dyno to see typed keys. It keeps only as many characters as your longest keyword, in memory, and never stores or sends them.
- **AI** sends your question, the conversation so far and the text a command includes to the service you set up, and to nobody else. The key is kept in the Keychain. Conversations are not saved. With Anthropic, a request that the chosen model declines may be answered by another of its models, because Dyno turns on Anthropic's fallback.
- **Currency:** Dyno downloads the European Central Bank's daily reference rates when you first convert a currency. What you type is not part of the request.
- **Sync** writes snippets, quicklinks, layouts, AI commands and command settings to the folder you choose, unencrypted. API keys, clipboard history and usage data are never synced or exported.
- **Extensions and scripts** are other people's programs. A script can do anything you can. A trusted extension cannot read your files or start programs, but it can use the network and read the clipboard.

`state.json` is atomically saved and includes timer deadlines, focus history, notes, checklist, preferences, launchers and weather caches. File imports create independent local copies; removing a shelf item removes only that copy. Place queries go to Apple, and selected coordinates can also go to Apple for time-zone lookup. Direct MET Norway requests expose truncated queried coordinates, your IP address and ordinary request metadata; MET Norway stores its service logs in Oslo. The app's own persistent `WeatherHTTP` cache stores forecast responses and HTTP metadata, honors `Expires`, revalidates with `Last-Modified`/`If-Modified-Since`, and persists `Retry-After` backoff for HTTP 429/503 responses. Removing a saved place does not delete its HTTP cache files; quit Dyno and clear local app data to remove them. See the [Privacy Notice](legal/PRIVACY.md). Browser media metadata stays local. Calendar logging may sync through the user's existing calendar provider if enabled.

Exchange rates: source ECB, the [euro foreign exchange reference rates](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html). They are published for information only. Rates between two currencies other than the euro are calculated by Dyno.

Weather data is credited to MET Norway under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), which permits commercial use with attribution. See MET Norway's [license](https://api.met.no/doc/License) and [service terms/privacy information](https://api.met.no/doc/TermsOfService). Dyno converts units, groups forecast samples into daily ranges and draws its own condition illustrations; it does not use Yr icons. The API limit is 20 requests per second per application across all installations, not per Mac. Saryam must agree with MET Norway before exceeding that aggregate limit; local caching alone does not enforce a fleet-wide limit.

Unreadable state is preserved and automatic writes are disabled rather than overwriting your data. Open the data folder from Settings, back up and rename the unreadable `state.json`, then restart to reset. File import failures and save errors are shown in the island footer.

## Tests

```sh
./scripts/test.sh
```

Runs the core logic, the app-level cases (launcher flows, clipboard, scripts, sync, extensions), the browser bridge, the media service, release packaging and the weather transport. It needs Node.js and python3. The cases use a private data folder and never touch your data. They do not prove permissions, other apps or hardware; [QA.md](docs/QA.md) lists the manual checks.

```sh
bash scripts/render-design.sh docs/screenshots main   # draw every main screen, light and dark
bash scripts/render-design.sh .build/glass glass          # show and photograph the glass; needs an unlocked display
bash scripts/measure.sh                               # time opening, searching, copying and the dashboard
python3 scripts/measure-idle.py <pid> 60              # processor use of a running Dyno
```

The pictures use made-up content. For a development run with separate data, set `DYNO_DATA_DIR` to another folder.

Optional live weather validation, after a development build: `./scripts/weather-smoke.sh`. This intentionally searches Apple Maps for London and fetches a MET Norway forecast through the HTTP cache; it does not load or change your app state or use your device location. It needs network access and is separate from the offline regression suite.

## Signing your own build

The local build has an ad-hoc signature. With a **Developer ID Application** identity of your own:

```sh
DYNO_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build.sh
DYNO_NOTARY_PROFILE="your-keychain-profile" ./scripts/notarize.sh
```

If you give your version to others, use another name, icon and bundle identifier (`packaging/Info.plist`), and put your own repository in `packaging/release.json`, or it will announce the updates of this one. [RELEASING.md](docs/RELEASING.md) describes how Saryam makes the official releases. Never put passwords, tokens or private keys in the repository.

## Structure

- `Sources/DynoCore`: logic without interface or input and output: clocks, weather, search and ranking, calculator, placeholders, clipboard rules, window geometry, sync merging, extension manifests.
- `Sources/Dyno`: the app: windows, views, store and system adapters. `Launcher/` holds the launcher, `Dashboard/` the system readings, `Extensions/` the JavaScript host.
- `Examples/Extensions`: a small extension that shows the format.
- `Tests`, `packaging`, `scripts`, `docs`, `legal`.

## License

Copyright © 2026 Saryam Engineering Private Limited.

The source code is free software under the [GNU General Public License, version 3](LICENSE): you may use, study, change and share it, and what you share must stay under that license. It comes without any warranty. The bundled [MediaRemote Adapter](Vendor/MediaRemoteAdapter/LICENSE) has its own BSD license, and the services Dyno uses are listed in the [third-party notices](legal/THIRD_PARTY_NOTICES.md).

The license does not include the Dyno name, the dinosaur drawing or the app icon, except as needed to say where the code comes from. The official download is offered under the [terms](legal/TERMS.md) shown when Dyno first opens.
