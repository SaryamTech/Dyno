# Guide

How Dyno behaves in detail. For a short overview, start with the [README](../README.md). [FEATURES.md](FEATURES.md) lists what works, what is limited, and what is automated-tested.

- [Launcher](#launcher)
- [Island](#island)
- [Local MCP Server](#local-mcp-server)
- [Timer & eye-break semantics](#timer--eye-break-semantics)
- [Permissions and integrations](#permissions-and-integrations)
- [Data and privacy](#data-and-privacy)

## Launcher

**Command–Space** opens the launcher. Change it in Launcher settings. macOS does not tell an app when another app already uses a shortcut, so pick another one if it does not respond.

That is Spotlight's shortcut too. Spotlight does not answer to it while Dyno runs, and gets it back when Dyno quits. One switch, on the last page of the welcome and in Launcher settings, leaves it to Spotlight; the launcher then opens with **Option–Shift–Space**.

| Key | What it does |
|---|---|
| Type | Search apps, commands, snippets, quicklinks, scripts, and screenshot OCR text; enter calculations (`18% of 2400`, `5 km in miles`, `120 usd in inr`, `timer 10 tea`); or run instant developer micro-tools (`uuid`, `pass 24`, `b64 <text>`, `url <text>`, `sha256 <text>`, `json {...}`, `qr <url>`, `count <text>`, `epoch`) |
| Plain-English file filters | In the **Files** tab, combine file types (`pdfs`, `images`, `screenshots`, `videos`, `audio`, `docs`, `spreadsheets`, `slides`, `code`, `zips`, `folders`), folders (`in downloads`, `on desktop`, `in documents`), dates (`today`, `yesterday`, `last hour`, `this week`, `last week`, `this month`, `last month`, `this year`, `last year`, `recent`, `last 3 days`, `past 2 weeks`), sizes (`over 5mb`, `under 2mb`, `big`/`large`, `huge`, `small`), and filename words |
| ↑ ↓, Control–N/P | Move the selection; one click runs a row |
| Return, Command–Return | First and second action. Destructive confirmations require Command–Return |
| Command–K | All actions of the selected row, with their shortcuts (including inline PDF/image tools on files) |
| Command–1 … 6 | Jump straight to any Launcher tab (All, Files, Clipboard, Snippets, Emoji, Ask) from any tab or sub-page; hold Command to see tab numbers |
| Option–1 … 9 | Run one of the first nine rows directly; hold Option to see the row numbers |
| Tab, Shift–Tab | Cycle between Launcher tabs |
| Escape | Close the drawer, clear the text, go back, then close |
| Command–comma | Launcher settings |
| Command–Q, Command–W | Close the launcher; on an open app, Command–Q quits that app |

If you switch to another window, the launcher keeps its page for 90 seconds. An edited form stays until you save or discard it, or until Dyno quits.

## Island

Click the island or menu-bar icon to open it. Hover widens and thickens the compact island without opening it. **Control–Option–Space** toggles it; **Control–Option–D** always reveals it, including over fullscreen apps without activating Dyno or switching Spaces. **Escape** and clicks genuinely outside the island collapse it (clicks anywhere inside the island or its bottom tab bar stay open). Inside the expanded island, press **Command–1 … 5** (or **Command–[ / ]**) to switch directly between tabs, and **Option–1 … 4** inside Focus to switch between Focus, Breaks, Timers, and Stopwatch.

Every expanded tab uses the same 560 × 500-point frame, clamped to the available display, so switching sections never resizes the island. The island has **five tabs**:

1. **Home (Overview)**: Interactive Now Playing controls with seek scrubber, next meetings with 1-click Join, live CPU/memory/storage/network/battery meters (sampled only while visible), nearest running timer/focus tile, and smart eye-break tile. The sliders button opens Controls (volume, mic mute, Now Playing detection toggle, connected Bluetooth devices, and quick URL/app/Shortcut launchers).
2. **Focus**: Unified workspace with four sub-views — **Focus** (Pomodoro + synthesized Rain, Brown noise, Pink noise, and Metronome soundscapes), **Breaks** (Smart 20-20-20 Eye & Posture Breaks), **Timers** (concurrent named countdowns), and **Stopwatch** (with laps).
3. **Shelf**: Drop zone onto the closed or open notch. Independent local copies with drag-out, native **Quick Look** preview, Share, Reveal, and 1-click offline **PDF & image tools** (Merge PDFs, Images → PDF, Compress PDF, Export PDF pages as PNGs, Extract first page, Compress/Convert/Resize images, Strip EXIF/GPS metadata, Vision OCR).
4. **Notes**: Local scratchpad, **natural-language tasks** (`Call Mom tomorrow 5pm`, `Submit report in 2 hours`, `Pay rent friday 10am`), and **two-way Apple Reminders** (view, add, and complete).
5. **Settings**: Appearance, Liquid Glass frosting, accent colour, Local MCP Server, updates, display/visibility, focus rituals, and legal/privacy controls.

## Local MCP Server

Dyno includes a built-in native Model Context Protocol (MCP) server (`Dyno.app/Contents/Helpers/DynoMCP`) that lets local AI tools (**Claude Code**, **Codex**, **Antigravity**, **Cursor**, etc.) invoke 14 local Dyno tools over an owner-only Unix domain socket (`~/Library/Application Support/Dyno/mcp.sock`, permissions `0600`). No TCP or network port is opened.

- Turn on **Settings → Local MCP Server** (off by default).
- Clipboard history access (`dyno_clipboard`) requires turning on a separate opt-in switch (`Allow MCP tools to read clipboard history`).
- Copy ready-to-paste setup commands for Claude Code, Codex, or JSON `mcpServers` config directly from Settings or **Launcher Settings → Local MCP**.

## Timer & eye-break semantics

Timers use persisted wall-clock deadlines. Sleep and quitting do not pause them. macOS delivers already-scheduled notifications when allowed; **Dyno does not wake a sleeping Mac** or run while quit.

A focus deadline missed during sleep or quitting completes once when the app resumes. Skips do not count as completed work.

Smart 20-20-20 eye breaks count continuous screen time, display a 10-second preview in the closed notch before each break, and automatically pause when your Mac's audio input is active (call detection via CoreAudio without recording audio or requesting microphone permission), when an app is fullscreen, or when you step away (idle time resets the work interval).

## Permissions and integrations

System Now Playing detection starts automatically and can be paused in Controls. Everything else is optional, and Dyno asks for a permission only when you first use the feature that needs it.

- **Accessibility**: pasting into other apps, snippet keywords, arranging and switching windows, searching menus and reading selected text.
- **Microphone and Speech Recognition**: dictation only. Recognition runs on-device on this Mac.
- **Screen Recording**: only for “Copy text from the screen”.
- **Automation (Finder, System Events)**: only for commands such as Empty Trash, Restart and switching light/dark mode.
- **Folders**: macOS asks once when you open the **Files** tab (so Spotlight includes Downloads, Documents, and Desktop) or when you pick a folder for screenshots, scripts, or sync.
- **Notifications**: enable in Dyno Settings for timer and focus completion alerts.
- **Calendar / Reminders**: connect explicitly from Controls or Notes. Calendar logging is separately opt-in in Settings.
- **Bluetooth**: opt-in listing of connected paired device names.

### System media implementation and limits

The bundled [MediaRemote Adapter](../Vendor/MediaRemoteAdapter/PROVENANCE.md), pinned and built from source under its BSD license, uses Apple's private MediaRemote framework through the system Perl executable. It is not an Apple-supported API; future macOS updates may break it. Metadata is read locally without artwork, kept in memory, and never sent to a server or saved to disk.

## Data and privacy

No telemetry, analytics or account service. State lives at:

```text
~/Library/Application Support/Dyno/state.json
~/Library/Application Support/Dyno/Shelf/
~/Library/Application Support/Dyno/mcp.sock        only while Local MCP Server is enabled (mode 0600)
~/Library/Application Support/Dyno/Launcher/       snippets, quicklinks, layouts, usage, exchange rates, recognised text
~/Library/Application Support/Dyno/Clipboard/      clipboard history and copied images
~/Library/Application Support/com.Saryam.Dyno.shortcuts/   which Spotlight shortcuts are off because of Dyno
```

See the [Privacy Notice](../legal/PRIVACY.md) for full details. Unreadable `state.json` files are preserved untouched rather than overwritten.
