<div align="center">

<img src="assets/branding/Dyno-Mark-Animated.svg" alt="Dyno, a red dinosaur" width="120">

# Dyno

**A Dynamic Island, keyboard launcher, offline file workbench, and local MCP server for your Mac — in one native Swift app.**

[![Latest release](https://img.shields.io/github/v/release/SaryamTech/Dyno?label=release&color=FF3150)](https://github.com/SaryamTech/Dyno/releases/latest) ![macOS 14 or newer](https://img.shields.io/badge/macOS-14%20or%20newer-1C1033) ![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-native-1C1033) [![GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-1C1033)](LICENSE)

### [Download for Mac](https://github.com/SaryamTech/Dyno/releases/latest)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/hero-dark.png"><img src="docs/pictures/hero-light.png" alt="A Mac with Dyno: the island around the notch and the launcher in the middle of the screen"></picture>

</div>

The **island** at the top of your screen keeps media, focus, smart eye breaks, timers, a drop shelf with offline PDF/image tools, and notes/reminders one click away. The **launcher** opens on **⌘Space** with apps, plain-English file filters, screenshot OCR, clipboard history, snippets, developer micro-tools, and window controls. And the built-in **Local MCP Server** lets Claude Code, Codex, Antigravity, or Cursor use Dyno's tools directly on your Mac. No account, no telemetry.

## The island at rest

It wraps around the notch and stays out of your way: solid, small, and only as wide as it needs to be.

<table>
  <tr>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/idle-resting-dark.png"><img src="docs/pictures/idle-resting-light.png" alt="The closed island with the dinosaur"></picture><br><b>Nothing going on</b><br>Only Dyno, keeping watch.</td>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/idle-music-dark.png"><img src="docs/pictures/idle-music-light.png" alt="The closed island with a note and a pause button"></picture><br><b>Something is playing</b><br>Pause and play without opening anything.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/idle-timer-dark.png"><img src="docs/pictures/idle-timer-light.png" alt="The closed island with a timer at 04:12"></picture><br><b>A timer runs</b><br>Timers, focus sessions, and 10-second eye-break previews stay in sight.</td>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/idle-focus-dark.png"><img src="docs/pictures/idle-focus-light.png" alt="The closed island with a focus session at 14:22"></picture><br><b>You are in focus</b><br>Pomodoro sessions with local rain, brown/pink noise, or metronome soundscapes.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/idle-hover-dark.png"><img src="docs/pictures/idle-hover-light.png" alt="The closed island, a little larger under the pointer"></picture><br><b>Drop onto the notch</b><br>Drag files straight onto the island to stage, preview, compress, or merge them.</td>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/idle-no-notch-dark.png"><img src="docs/pictures/idle-no-notch-light.png" alt="The closed island as a floating capsule"></picture><br><b>No notch? No problem</b><br>On an iMac or external display it floats below the top edge.</td>
  </tr>
</table>

## Five focused island tabs

Click the island or press **Control–Option–Space**. Drawn on Liquid Glass (with customizable frosting or solid look), organized into five sharp tabs:

1. **Home** — Interactive Now Playing controls with seek scrubber, next meeting with 1-click Join, live CPU/memory/storage/network/battery meters, active timer/focus tile, and smart eye-break status.
2. **Focus** — Pomodoro timer + synthesized local **ambient sounds** (Rain, Brown noise, Pink noise, Metronome), **Smart 20-20-20 Eye & Posture Breaks** (auto-pauses on calls, fullscreen, or idle), concurrent named **Timers**, and a **Stopwatch** with laps.
3. **Shelf** — Notch drop zone with native **Quick Look** preview and 1-click offline **PDF & image tools** (merge PDFs, split, compress, PDF ↔ PNG, compress/convert/resize images, strip EXIF/GPS metadata, copy text via Vision OCR).
4. **Notes** — Fast local scratchpad, **natural-language tasks** (`Call Mom tomorrow 5pm`), and **two-way Apple Reminders** (view, add, and complete).
5. **Settings** — Appearance, Liquid Glass frosting, accent colour, Local MCP Server setup, updates, and privacy controls.

<div align="center">

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/island-overview-dark.png"><img src="docs/pictures/island-overview-light.png" alt="The dashboard: music with seek scrubber, calendar, processor, memory, storage, network, battery, focus and eye breaks" width="640"></picture>

</div>

<table>
  <tr>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/island-focus-dark.png"><img src="docs/pictures/island-focus-light.png" alt="The focus page with soundscapes, smart eye breaks, timers and stopwatch"></picture><br><b>Focus, Eye Breaks & Timers</b><br>Pomodoro with Rain, Brown & Pink noise, 20-20-20 eye breaks, concurrent timers and stopwatch.</td>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/island-notes-dark.png"><img src="docs/pictures/island-notes-light.png" alt="Notes and natural-language tasks"></picture><br><b>Notes, Tasks & Reminders</b><br>Scratchpad, natural-language task dates and two-way Apple Reminders.</td>
  </tr>
</table>

## The launcher

Press **Command–Space** and type. Spotlight makes room for it while Dyno runs, and gets its shortcut back when Dyno quits. One switch turns that off.

<table>
  <tr>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/launcher-search-dark.png"><img src="docs/pictures/launcher-search-light.png" alt="Searching for cal finds Calendar and Calculator"></picture><br><b>Find anything — plus plain-English file filters</b><br>Apps, commands, screenshot OCR matches, and filters like <code>pdfs from last week over 5mb</code> or <code>screenshots today</code>.</td>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/launcher-currency-dark.png"><img src="docs/pictures/launcher-currency-light.png" alt="120 usd in inr, answered in the launcher"></picture><br><b>Instant answers & developer micro-tools</b><br>Math, units, currencies, plus <code>uuid</code>, <code>pass 24</code>, <code>b64</code>, <code>url</code>, <code>sha256</code>, <code>json</code>, <code>qr</code>, <code>count</code>, and <code>epoch</code>.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/launcher-clipboard-dark.png"><img src="docs/pictures/launcher-clipboard-light.png" alt="The clipboard history with a preview"></picture><br><b>Paste it again</b><br>A private clipboard history, off until you want it, and strictly on this Mac.</td>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/launcher-snippets-dark.png"><img src="docs/pictures/launcher-snippets-light.png" alt="The list of snippets"></picture><br><b>Type less</b><br>Snippets with keywords, dates, clipboard, and fill-in blanks.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/launcher-ask-dark.png"><img src="docs/pictures/launcher-ask-light.png" alt="An answer from an AI model"></picture><br><b>Ask</b><br>Optional AI chat and commands with your own key or a local model (hidden until configured).</td>
    <td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/launcher-emoji-dark.png"><img src="docs/pictures/launcher-emoji-light.png" alt="The emoji page"></picture><br><b>Say it with a face</b><br>2,000+ emoji and symbols, found instantly by name.</td>
  </tr>
</table>

It also arranges windows, switches open windows, searches menu bar items of the front app, takes on-device dictation, grabs text off the screen, runs your local scripts, and gives any command a custom shortcut.

## Local MCP Server (Claude Code, Codex, Antigravity, Cursor)

Dyno ships a native stdio MCP helper (`Dyno.app/Contents/Helpers/DynoMCP`) that connects over an owner-only local Unix socket (`mode 0600`, zero network ports). Turn on **Settings → Local MCP Server** and connect your local AI coding harness in one command:

**Claude Code:**
```sh
claude mcp add dyno -- "/Applications/Dyno.app/Contents/Helpers/DynoMCP"
```

**Codex:**
```sh
codex mcp add dyno -- "/Applications/Dyno.app/Contents/Helpers/DynoMCP"
```

**Antigravity / Cursor / generic `mcpServers` JSON:**
```json
{
  "mcpServers": {
    "dyno": {
      "command": "/Applications/Dyno.app/Contents/Helpers/DynoMCP"
    }
  }
}
```

**14 built-in local tools:** `dyno_status`, `dyno_focus`, `dyno_timer`, `dyno_eye_break`, `dyno_notes`, `dyno_tasks`, `dyno_shelf`, `dyno_clipboard` (separate opt-in), `dyno_search_files`, `dyno_ocr`, `dyno_pdf_tool`, `dyno_image_tool`, `dyno_calculate`, and `dyno_notify`.

## Install

**With Homebrew:**

```sh
brew install --cask saryamtech/tap/dyno
```

**Or manually:**

1. Download the **DMG** from [Releases](https://github.com/SaryamTech/Dyno/releases/latest) and open it.
2. Drag Dyno onto Applications.
3. Open it. A short welcome shows you around.

Dyno needs macOS 14 or newer and Apple Silicon. Liquid Glass needs macOS 26; older versions show a frosted look. The download is signed by Saryam Engineering Private Limited and notarized by Apple.

**To update,** run `brew upgrade --cask saryamtech/tap/dyno` (or quit Dyno, drag the new DMG onto Applications and choose Replace). Your settings, notes and permissions stay. Dyno looks for a new version once a day and tells you; you can switch that off in Settings → Updates.

## Private by design

- No telemetry, no analytics, no account. Your data stays in a folder on your Mac.
- Every PDF tool, image tool, QR generator, Vision OCR pass, focus soundscape, and MCP tool runs 100% locally.
- Dyno asks for a permission only when you first use the feature that needs it.
- The network is used only for ECB exchange rates (when converting currency), daily GitHub update checks, and an AI provider if you configure one yourself.

The [guide](docs/GUIDE.md#data-and-privacy) and the [privacy notice](legal/PRIVACY.md) have every detail.

## Learn more

- **[Guide](docs/GUIDE.md)**: every key, island behavior, Local MCP, permissions, data
- **[Features](docs/FEATURES.md)**: full feature matrix, limits, and test coverage
- **[Building](docs/BUILDING.md)**: toolchain, tests, signing your own build, structure
- **[Design](docs/DESIGN.md)**: the principles Dyno is built on

## Build it yourself

Written in Swift with SwiftUI, AppKit, PDFKit, ImageIO, CoreImage, Vision, AVFoundation, and CryptoKit — zero third-party Swift packages. You need only the macOS Command Line Tools, not Xcode.

```sh
git clone https://github.com/SaryamTech/Dyno.git
cd Dyno
bash scripts/build.sh
open dist/Dyno.app
```

## License

Copyright © 2026 Saryam Engineering Private Limited.

The source code is free software under the [GNU General Public License, version 3](LICENSE): you may use, study, change and share it, and what you share must stay under that license. It comes without any warranty. The bundled [MediaRemote Adapter](Vendor/MediaRemoteAdapter/LICENSE) has its own BSD license, and the services Dyno uses are listed in the [third-party notices](legal/THIRD_PARTY_NOTICES.md).

The license does not include the Dyno name, the dinosaur drawing or the app icon, except as needed to say where the code comes from. The official download is offered under the [terms](legal/TERMS.md) shown when Dyno first opens.
