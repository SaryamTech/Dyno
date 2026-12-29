# Dyno 2: island and launcher in one app

This is the design and build plan for the combined app. What actually works is recorded in [FEATURES.md](FEATURES.md); measured numbers are in [PERFORMANCE.md](PERFORMANCE.md).

## One app, two surfaces

- **Island**: ambient. Always there, glanceable, mouse first. It answers “what is happening?”
- **Launcher**: on demand. One shortcut, keyboard first. It answers “do this for me.”

Both read the same `DynoStore`, theme, accent colour, permissions and data folder. Anything the launcher starts that keeps running (timers, focus) shows up on the island. Two launcher features are also useful at a glance, so they appear on the island: recent clipboard items (own tab) and the next meetings (dashboard).

## Visual language

The launcher is the island pulled down to working size. It uses the same solid canvas (black in dark, near white in light), continuous corners, rounded uppercase section labels, light rounded numerals, and accent capsule marker. It does not use a vibrancy panel.

- **Search line** on top, led by the dinosaur mark. A sub-page shows a labelled back capsule there instead.
- **Rows** are 36 pt. The selected row carries the island's accent capsule at its leading edge and a faint accent tint. What Return does is written at the right of the bottom bar. One click runs a row. The pointer changes the selection only when it moves.
- **Tab strip** along the bottom, the same idea as the island's: All, Apps, Files, Clipboard, Snippets, Emoji, Windows, Ask. Tab and Shift-Tab move through it and keep the typed text.
- **Action drawer** slides over the trailing edge with Command-K. It lists every action with its shortcut and can be filtered by typing.
- **Answers** (calculator, conversions) use one large row in the island's numeral style.
- **Glass.** The open island and the launcher are Liquid Glass on macOS 26 and frosted before that, with a share of the canvas over it that people set in Settings → Look & feel. Solid is one click away, and Reduce Transparency or Increase Contrast choose it by themselves. The closed island is always solid. Below a camera notch the glass starts under the notch. Text on glass has stronger inks, measured against a white window behind Dark and a black one behind Light.
- **Cards** on every island page share one neutral surface with a hairline, corner and label. A page that goes on past an edge fades out there.
- **Controls** are the same in both surfaces and drawn by the app: buttons, segments, menus, switches, sliders, steppers, ticks and links. Each is one stop for Tab, answers the arrow keys where it has a value, and tells VoiceOver its name and value. The menu that opens, the colour panel and the date field are those of macOS.
- **Weather** is drawn in ink, because red rain would read as a warning.
- **Accent** is for navigation, graphs, the chosen value of a control, the one main button and the focus outline.
- **Status** colours mean a problem: orange for attention, red for urgent, each with a symbol. Normal battery, storage and memory are neutral. Buttons that delete are red whatever the accent.
- **Text** has two inks. The secondary one reaches at least 4.5:1 on every surface it sits on, also as the prompt of an empty field. Buttons that cannot be used keep readable text on a neutral surface.
- **Focus** is an accent outline in the shape of the control, drawn by the app in place of the system ring, always inside the island's outline.
- **Motion**: the island's shape uncovers a page that stands still, with one curve. The launcher fades in and out, its tab marker slides, and a page moves a few points in its direction. Typing and results never wait for it.
- Reduce Motion removes all movement. Every row is one VoiceOver element with a kind, value and hint. The keyboard stays in the search field, so the launcher speaks what the arrow keys select, its messages and its questions.

## Decisions and defaults

| Topic | Decision | Why |
|---|---|---|
| Launcher shortcut | Command-Space, configurable; one switch gives it back to Spotlight and uses Option-Shift-Space | The publisher's decision: people expect a launcher there. The welcome says so and has the switch. Settings with the earlier default, Option-Shift-Space, move to it once; an `edition` number in the settings tells that from the same keys chosen later. |
| First start | A window of its own with a drawn, animated scene, the terms and three things to know. Every update shows the picture once with what is new, and the terms again if they changed; Settings → About & legal shows it again. The island stays closed until the terms are accepted. | A welcome worth remembering, and the terms are read where they are accepted. |
| Installer window | Only Dyno, an arrow and the Applications folder | Nothing else to wonder about. The terms are in the app. |
| Conflicts | System shortcuts, except Spotlight's, and other Dyno shortcuts are refused with the reason. Other apps' shortcuts cannot be detected. | Tested: macOS returns success for a combination another app already holds, even with exclusive registration. The settings text says so. |
| Spotlight's shortcuts | If the launcher uses the keys of one, that one is off while Dyno runs. On by default, one switch in the settings, shown only for other keys that Spotlight has on this Mac; for Command-Space the switch above covers both. | Otherwise both answer. See below. |
| Clipboard history | Off until the user turns it on from the Clipboard page | It records sensitive material, so it needs a clear choice. |
| Clipboard limits | 200 items, 30 days, 5 MB per item, 500 MB in total, password managers excluded | Small, private defaults. |
| Accessibility | One request, when a feature that needs it is first used | Snippet expansion, pasting, windows, window switching and menu search all need it. |
| Typed text | Kept only in memory, no longer than the longest snippet keyword | Nothing typed is ever stored or sent. |
| Currency | ECB euro reference rates, fetched when a currency is first converted, cached for the day | No key or account, reuse allowed with the source cited. The query is never sent. |
| Emoji names | From the Unicode data built into Swift plus Dyno's own search words | No third-party data to license. |
| AI | Off until configured. Anthropic, OpenAI-compatible, or a local server. Key in Keychain. | Nothing leaves the Mac without the user's own key or server. |
| Dictation, OCR | On-device only. If a language has no on-device model, Dyno says so and stops. | No silent fallback to Apple's servers. |
| AI conversations | Kept in memory only | A saved history would be one more store of private text. |
| AI fallback | On for Anthropic models that support it | A declined request is answered by another model instead of failing. |
| Media | One helper that reports changes | Starting a helper every second cost 2–3% of a core. |
| File search | Files opened before at once; Spotlight for all files from three letters, newest 10,000 matches where a word begins, then inside words if few were found | One or two letters match a large part of the disk and kept Spotlight busy for up to 8 seconds. |
| What file search leaves out | `Library`, hidden folders and `node_modules`, after the answer | Spotlight cannot leave out a folder. Naming the wanted folders instead makes macOS ask for access to Documents, Desktop and Downloads. The former limit of 1,500 was too low: on the test Mac, 1,495 of the newest 1,500 names beginning with “readme” were in `node_modules`. |
| Clipboard search | The first 20,000 characters of an entry, prepared once, searched off the main thread | Searching everything on every letter held up typing. The entry itself is kept whole. |
| Leaving the launcher | Its page is kept for 90 seconds. A form with changes is kept until it is saved or discarded, in memory only | A look at another window must not cost what was typed. |
| Command-Q, Command-W, Command-comma in the launcher | The first two close the launcher, except on a row where Command-Q quits an app; the last opens the launcher settings | Quitting Dyno by accident would also take the island away. Dyno quits from the island or the menu bar. |
| Keyboard and the island | It can have the keyboard only while someone has it open, and closes when the launcher opens | AppKit gives the keyboard to any visible window that can have it, for example once the app has started. The closed island is always visible, and must not take the keyboard from another app. |
| Full-screen apps | macOS reports most changes; every 30 seconds Dyno looks once itself, off the main thread | Some apps cover the screen without telling anyone. |
| Sync | Each Mac writes only its own file in the chosen folder and reads the others. Latest edit wins per record. | No file is ever written by two Macs, so folder services cannot create conflicts. |
| Never synced or exported | API keys, clipboard history, usage ranking, notes, files | Private or specific to one Mac. |
| Extensions | Off by default. Trust prompt per extension, shown again if its code changes. No file system or shell access. 10 seconds of processor time per call. | An extension is somebody else's code. |
| Scripts | Folder chosen by the user, confirmation before the first run and after a change | A script can do anything the user can. |
| Destructive commands | Restart, shut down, log out, empty Trash, quit all apps and uninstall always ask first. Only Command-Return or a click confirms | A second Return by accident must not delete anything. |

### Spotlight's shortcut

**How.** `CGSSetSymbolicHotKeyEnabled` switches one system shortcut on or off in the window server. The keys are read with `CGSGetSymbolicHotKeyValue`, so what counts is what is set on this Mac. The change lasts until logout and does not touch the saved keyboard settings (`com.apple.symbolichotkeys`), which Dyno only reads. It needs no permission. The calls are private; Apple's own Keyboard settings import them. That rules out the Mac App Store, but not distribution with a Developer ID. They were checked on macOS 26.3.1. If they are missing, the setting is not shown and Spotlight's keys are refused as before.

**Why not something else.** An event tap needs Accessibility. Editing the saved settings would outlive a crash and could overwrite the person's own choice.

**Giving it back.** `spotlight.json` lists what Dyno switched off and which running copies need it. It is written before a shortcut goes off and cleared after it is back on. The last copy that needs it puts it back. What was already off is never listed, and what the person switches off in System Settings meanwhile stays off. A helper of about 6 MB, `DynoShortcutGuard`, runs only while a shortcut is off. It waits for its copy of Dyno to end and does the same work if Dyno could not. Without the helper nothing is switched off.

| What happens | Spotlight's shortcut |
|---|---|
| Quit, another shortcut, launcher shortcut or setting off | Back at once, by Dyno |
| Crash, forced quit, `kill` | Back at once, by the helper |
| Dyno and the helper killed together | Back when Dyno next starts and quits, or at the next login |
| Dyno hangs | Off until it is quit by force |
| Logout, restart, power loss | On at the next login, because the window server starts again from the saved settings; then Dyno's start decides |

The last row follows from how the call works and has not been tried. Everything above it was, except a hang.

**Again off.** Dyno looks again after wake, when the user's session comes back, when another app comes to the front and after each use of the shortcut. It does not poll. While Dyno runs, System Settings may show the shortcut as switched off.

## Data

```text
~/Library/Application Support/Dyno/
  state.json            island state and all preferences (including launcher preferences)
  Launcher/library.json snippets, quicklinks, aliases, favourites, layouts, AI commands
  Launcher/usage.json   what was opened, for ranking (this Mac only)
  Launcher/rates.json   last ECB rates
  Launcher/screenshots.json  recognised text of the chosen screenshot folder
  Clipboard/            history and images (this Mac only)
  Extensions/           per-extension storage
```

`state.json` decodes field by field: a missing field takes its default, so older files always load. New tabs are hidden through a separate key, so Dyno 1.0 can still read a file written by this version. `DYNO_DATA_DIR` points a development or test run at another folder; Keychain items then use a separate name as well.

## Code layout

- `Sources/DynoCore`: logic without UI or I/O, tested directly: matching, ranking, calculator, units, placeholders, clipboard rules, window geometry, sync merge, manifest parsing.
- `Sources/Dyno/Launcher`: window, search, pages and services.
- `Sources/Dyno/Extensions`: JavaScriptCore host, and the JavaScript runtime in `Resources/`.
- `Sources/Dyno/Dashboard`: system sampling and cards.
- `Sources/Dyno/ClipboardView.swift`: the island's clipboard tab.

A launcher page is a `LauncherSource`: it turns a query into sections of `LauncherItem`s, each with its actions and an optional detail pane. One list view draws all of them, so keyboard control, the action drawer and accessibility are written once.

## Order of work

1. A: reproduce the blue bar in a live window, fix it, repeat the same test.
2. B: migration-safe state, then the dashboard.
3. C1: launcher shell, apps, calculator, quicklinks, system commands, clipboard, emoji, files.
4. C2: snippets, windows, menus, scripts, aliases, favourites, fallbacks, hotkeys.
5. C3: AI, dictation, screen text, sync, export and import.
6. C4: extensions. Then uninstaller, calendar, notes search.
7. D: clipboard and meetings on the island.
8. Measure, render every screen, fix what looks wrong, update the documents.
