# Dyno feature matrix

What this version does, what limits it, and how far each part was checked. “Tested” means automated tests in this repository run it. “Not run live” means the code is there but it was never used with the real permission, service or hardware.

## Launcher

| Area | What it does | Limits | Checked |
|---|---|---|---|
| Window and keys | Command–Space, configurable; Spotlight does not answer to it while Dyno runs, unless switched off, full keyboard control, action drawer, light and dark, Reduce Motion; keeps its page for 90 seconds, a changed form until it is saved or discarded; speaks selection, messages and questions with VoiceOver | macOS does not report shortcuts taken by other apps. Spotlight's shortcut is switched with a private macOS call | Tested with key events in the app; drawn in both appearances |
| Search | Fuzzy matching, ranking that learns, aliases, favourites, fallbacks, a shortcut per command | | Tested |
| Calculator | Arithmetic, everyday percentages, powers, functions, length, weight, temperature, data and more | `time in <place>` is the only question about time zones; no calculations with dates | Tested |
| Currency | ECB daily reference rates, fetched on first use | About 30 currencies; for information only | Tested; the live file was read once on 29 December 2026 |
| Files | Files opened before from the first letter, all names in your home folder through Spotlight from the third; preview | No search inside files; no `Library`, hidden folders or `node_modules`; nor cloud folders that macOS keeps in `Library`. The first search for a very common word can take 5 seconds | Order, filter and typing tested; asks the real index in one test |
| Clipboard history | Text, links, colours, pictures, files; pin, filter, paste; exclusions, limits for items, age and total size, space used, pause, clear | Off until turned on; not encrypted on disk; search looks at the first 20,000 characters of a text | Rules and storage tested; pasting not run live |
| Snippets | Keywords, placeholders for date, time, clipboard, selection, arguments and cursor | Expansion needs Accessibility; does not work in password fields | Rules tested; expansion not run live |
| Quicklinks | Links and searches with placeholders, chosen app | | Tested |
| Emoji and symbols | Names from Unicode data plus Dyno's own words, skin tones as macOS supplies them | English names only | Tested |
| Windows | 20 positions, gaps, next display, undo, saved layouts, window switching | Needs Accessibility; some apps refuse sizes | Geometry tested; moving windows not run live |
| Menu search | Every item in the menu bar of the app in front | Needs Accessibility | Not run live |
| System commands | Lock, sleep, restart, shut down, log out, Trash, quit all, eject, volume, microphone, appearance and settings pages | Commands that lose work ask first. Locking uses a private macOS call | Confirmations tested; the commands themselves were not run live |
| Scripts | A folder of scripts with `@dyno.` headers, or the same headers with another launcher’s name, arguments, three output modes | Asks before the first run and after a change; no automatic refresh | Tested with real scripts |
| AI chat and commands | Anthropic, OpenAI-compatible or local server; streaming; commands on selected text | Conversations are not saved; text only | Requests, streaming and errors tested against recorded answers; no real service was called |
| Dictation | On-device speech recognition, copy or paste | Only languages with an on-device model | Not run live |
| Screen text | Search in a screenshot folder; copy text from an area | Up to 1,000 newest pictures; the area needs Screen Recording | Recognition tested; area capture not run live |
| Sync, export, import | One file per Mac in a folder you choose; latest edit wins | Not encrypted; not keys, clipboard, usage or notes | Merging and files tested; not tried with two Macs |
| Extensions | A common launcher format, from disk, off by default, trust per version | Part of the API only: [EXTENSIONS.md](EXTENSIONS.md) | Tested with Dyno's own extensions; no published extension was tried |
| Uninstaller | Finds an app's files in your Library, lets you keep some, moves the rest to the Trash | macOS apps are protected; system-wide files are not touched | Finding and rules tested; no real app was removed |
| Calendar and notes | Next events with meeting links; search in notes and tasks | Needs Calendar access | Link detection tested; not run with a real calendar |

## Island

| Area | Implemented | Remaining / caveats |
|---|---|---|
| Dashboard | Playback, next meeting, CPU and memory with one minute of history, storage, network, battery, next timer or focus, weather. Samples only while visible | Memory used is app + wired + compressed, as in Activity Monitor; its figure can differ slightly because it samples at other moments |
| Clipboard | Last eight items, copy, pin, delete; hidden with one switch | Needs clipboard history to be on |
| Keyboard focus | One set of controls, each one stop for Tab, with arrow keys for values. Every control has an accent outline inside the island's shape and scrolls into view; Tab goes round and leaves text fields | All tabs walked in live windows; the last cards of Settings and Tab after a click with the display locked |
| Native island | Identical 560 × 500 expanded frames, icon navigation with full-cell targets, stable-content hover, toggle/fullscreen reveal shortcuts, Escape/click-away, two-finger horizontal scroll/swipe navigation | Side-by-side animation, fullscreen Spaces and physical trackpad testing |
| Displays | Notch-aware geometry, notchless floating mode, display choice, hot-plug fallback | Test on all three physical Macs; one island at a time |
| Accessibility | Reduce Motion, labels/tooltips, keyboard text entry | VoiceOver and large-text hardware QA |
| Appearance | Neutral System/Light/Dark modes with coordinated accents across every tab, seven presets, any colour from the macOS picker, saved selection, reset to red, contrast-adjusted shades and button labels; concave attached shoulders, rounded floating silhouette, width, module visibility | Native picker interaction and multi-display checks; per-app exclusion rules |
| YouTube fallback | Optional Safari/Chrome Apple Events metadata and controls | Requires opt-in + browser JS permission; page structure can change; system source is now the default |
| System media / Zen | Automatic system Now Playing source, metadata, play/pause, next, finite seek/rewind; no browser extension or manifest setup | Private MediaRemote adapter, not an Apple-supported API; only sources that publish to macOS; OS/player compatibility and actual Zen playback require QA |
| Visualizer/artwork | Honest static YouTube branding | No artwork or audio-reactive visualizer |
| System | Battery/charging/low-battery messages, supported volume/input mute controls | No brightness/keyboard-backlight control or replacement of native HUDs |
| Devices | Opt-in connected paired Bluetooth names | No AirPods battery/switching/controls |
| Calendar | Upcoming 24-hour events, safe HTTPS meeting links | Interactive permission/meeting QA |
| Reminders | View and complete upcoming reminders | Interactive permission QA |
| File shelf | Independent background copies, drag out, open/reveal/share, clear confirmation | No inline Quick Look or cross-device transfer |
| Timers | Named concurrent timers, presets, pause/resume/restart, persisted deadlines, notifications | Does not wake a sleeping Mac; OS notification limits |
| Focus | Work/short/long cycles, config, skip/restart/reset, auto transitions, task labels | No hard commitment enforcement |
| Focus statistics | Local history, day/week/month/year charts, CSV | No cloud, iPhone or Watch sync |
| Focus extras | Metronome, optional dismissible break screens, interruption confirmation | No enforced fullscreen; interaction QA |
| Calendar logging | Opt-in new completed work → writable default calendar; duplicate marker | No retroactive upload, calendar picker or bidirectional sync; EventKit QA |
| Blocking | Not implemented | App/site enforcement requires a separate permissioned design; no hosts edits or process killing |
| Stopwatch | Pause/resume/reset, laps, persisted state | Cumulative lap display |
| Weather | Multiple cities, search, hours, weekdays, wind and rain in the units of your region, current/hourly/five-day, animated conditions, cache | No automatic GPS, severe-weather alerts, radar; provider availability/terms apply |
| Productivity | Local scratchpad/checklist, URL/app launchers, Apple Shortcut launch | Notes are not synced |
| Notifications | Own timers/focus completion banners/sounds | No arbitrary third-party notification mirroring/replies |
| Lock screen | Not implemented | No private lock-screen injection |
| Login | SMAppService opt-in | Install in Applications and approve as needed |
| Distribution | arm64 app packaging, local signature, Developer ID/notary scripts | Account-specific signing and Apple notarization not performed |
