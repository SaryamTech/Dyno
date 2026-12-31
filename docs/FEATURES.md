# Dyno feature matrix

What this version does, what limits it, and how far each part is covered by automated tests.

## Launcher

| Area | What it does | Limits | Checked |
|---|---|---|---|
| Window and keys | Command–Space (configurable), quiet Spotlight while running, full keyboard control, action drawer, Liquid Glass & Solid, light/dark, Reduce Motion, VoiceOver announcements | macOS does not report shortcuts held by other apps; Spotlight quieting uses a private macOS call | Tested with key events in the app |
| Search & unified OCR | Fuzzy matching with learning, aliases, favourites, fallbacks, custom hotkeys, plus top in-memory screenshot OCR matches right in root search | Screenshot OCR requires picking a screenshots folder | Tested |
| Calculator & currency | Arithmetic, percentages, powers, functions, units, `time in <place>`, ECB daily reference currency rates | ~30 currencies; informational only | Tested |
| Developer micro-tools | `uuid`, `pass [8–64]`, `b64`, `url`, `sha256`, `json` (pretty + minify + validation), `qr` (live image preview + copy/save PNG), `count`, `epoch` | 100% offline | Tested |
| Smart file search | Recently opened files immediately + Spotlight home search with plain-English filters (`pdfs from last week over 5mb`, `screenshots today`, `images under 2mb`) + inline PDF/image/OCR actions | Excludes `Library`, hidden folders, `node_modules` | Parser & Spotlight tested |
| Clipboard history | Text, links, colours, pictures, files; pin, filter, paste; exclusions, size/age/count limits, pause, clear | Off by default; unencrypted on disk | Tested |
| Snippets & Quicklinks | Keywords, placeholders (`{date}`, `{clipboard}`, `{selection}`, `{cursor}`, `{argument}`), quicklink searches | Expansion requires Accessibility; skipped in password fields | Tested |
| Emoji and symbols | 2,000+ Unicode symbols & emoji, searched by name and keywords | English names | Tested |
| Windows & menus | 20 tile placements, gaps, next display, restore, saved layouts, Switch Windows page, front-app menu bar search | Requires Accessibility | Geometry & flow tested |
| System commands & scripts | Power, Trash, appearance, volume, mic mute, settings panes, user scripts (`@dyno.` headers) with trust-per-digest | Destructive commands confirm with ⌘↩ | Tested |
| AI chat & dictation | Optional Anthropic, OpenAI-compatible, or local model server (`Ask` tab hidden until configured); on-device speech dictation | Conversations kept in memory only | Protocol & streaming tested |
| Sync & uninstaller | Folder-based library sync (snippets, quicklinks, layouts, aliases); safe app leftover finder | Unencrypted sync file; system apps protected | Tested |

## Island (5 tabs)

| Area | Implemented | Remaining / caveats |
|---|---|---|
| Home (Dashboard) | Interactive Now Playing with seek scrubber, next meetings with Join links, live CPU/memory/storage/network/battery meters (sampled only while open), timer/focus tile, smart eye-break tile, Controls drawer | Memory used matches Activity Monitor approximation |
| Focus & ambient sounds | Pomodoro cycles, history chart, CSV export, optional Calendar logging, dismissible break screen, synthesized local **Rain**, **Brown noise**, **Pink noise**, and **Metronome** soundscapes | No hard app/site blocking |
| Smart 20-20-20 eye breaks | Configurable interval & break length, posture & blink reminders, 10s idle-notch preview, fullscreen calm overlay with Snooze/Skip/Esc, smart auto-pause on active calls (CoreAudio input-in-use, zero mic permission), fullscreen apps, and idle reset | Not a medical device |
| Timers & Stopwatch | Concurrent named timers (persisted deadlines across sleep), presets, stopwatch with laps | Does not wake a sleeping Mac |
| Drop Shelf & offline file tools | Drag onto closed/open notch, drag out, native **Quick Look** preview, Share, Reveal, and 100% offline **PDFKit & ImageIO tools** (Merge PDFs, Images → PDF, Compress PDF, Split PDF, PDF → PNGs, Compress/Convert/Resize images, Strip EXIF/GPS, Vision OCR) | Independent shelf copies; originals untouched |
| Notes, Tasks & Reminders | Local scratchpad, **natural-language task dates** (`tomorrow 5pm`, `friday 10am`, `in 2 hours`), **two-way Apple Reminders** (view, add, complete) | Notes stay local on this Mac |
| Local MCP Server | Built-in `DynoMCP` stdio helper + owner-only Unix socket (`mode 0600`, zero network ports) exposing **14 tools** to Claude Code, Codex, Antigravity, Cursor; off by default; separate clipboard opt-in | Requires local AI client configuration |
| Native island & Liquid Glass | Fixed 560 × 500 expanded size, notch-aware & floating modes, Liquid Glass on macOS 26 (frosted fallback on macOS 14–15), solid idle notch, full-area click retention (only outside clicks dismiss), smooth scroll without stalling | Multi-display & hardware QA recommended per release |
