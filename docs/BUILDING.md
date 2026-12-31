# Building Dyno

## Build and run

```sh
./scripts/build.sh
open dist/Dyno.app
```

The script compiles a real `.app`, generates its icon, includes privacy descriptions and applies an ad-hoc signature for local development. Quit Dyno before rebuilding. This compiler-based path does not require SwiftPM or a working Xcode IDE, only matching macOS Command Line Tools.

The app is a menu-bar utility, not a Dock app.

You can also open `Package.swift` in a healthy Xcode installation for source navigation and run `swift test` with a matched toolchain. **Launch the packaged app, not `swift run`**: macOS permissions and notifications require proper bundle metadata.

## Toolchain

The scripts test the default SDK first and fall back to an installed one that matches the compiler. They do not change `xcode-select`.

To select a particular compatible SDK explicitly:

```sh
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/build.sh
```

## Tests

```sh
bash scripts/test.sh
```

Runs the core logic, the app-level cases (launcher flows, clipboard, scripts, sync, file search, text recognition, live Local MCP server), the standalone `DynoMCP` stdio integration tests, the media service regression suite, and release packaging checks. It needs only the Swift toolchain and `python3`. The cases use a private data folder and never touch your data. They do not prove permissions, other apps or hardware; [QA.md](QA.md) lists the manual checks.

```sh
bash scripts/render-design.sh docs/screenshots main   # draw every main screen, light and dark
bash scripts/render-design.sh .build/glass glass          # show and photograph the glass; needs an unlocked display
bash scripts/render-design.sh docs/pictures page          # the pictures of the README, in the same way
bash scripts/measure.sh                               # time opening, searching, copying and the dashboard
python3 scripts/measure-idle.py <pid> 60              # processor use of a running Dyno
```

The pictures use made-up content. For a development run with separate data, set `DYNO_DATA_DIR` to another folder.

## Signing your own build

The local build has an ad-hoc signature. With a **Developer ID Application** identity of your own:

```sh
DYNO_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build.sh
DYNO_NOTARY_PROFILE="your-keychain-profile" ./scripts/notarize.sh
```

If you give your version to others, use another name, icon and bundle identifier (`packaging/Info.plist`), and put your own repository in `packaging/release.json`, or it will announce the updates of this one. [RELEASING.md](RELEASING.md) describes how Saryam makes the official releases. Never put passwords, tokens or private keys in the repository.

## Structure

- `Sources/DynoCore`: pure Swift logic without UI: clocks, smart eye breaks, natural-language task parser, smart file query parser, offline micro-tools, native PDF/image/QR/OCR tools, search and ranking, calculator, placeholders, clipboard rules, window geometry, sync merging, and MCP JSON-RPC protocol/socket transport.
- `Sources/Dyno`: the native macOS app: windows, views, store, focus sound synthesizer, Local MCP Unix socket server, launcher, and dashboard readings.
- `Sources/DynoMCP`: standalone native stdio MCP helper (`Contents/Helpers/DynoMCP`) for Claude Code, Codex, Antigravity, Cursor, and other local MCP clients.
- `Sources/DynoShortcutGuard`: helper that restores Spotlight's shortcut cleanly on exit.
- `Tests`, `packaging`, `scripts`, `docs`, `legal`.
