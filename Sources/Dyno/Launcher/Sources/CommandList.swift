import AppKit
import DynoCore
import SwiftUI

/// Dyno's own commands. Their identifiers are stored with aliases and shortcuts, so they must not change.
@MainActor enum CommandList {
    /// Shown before anything is typed.
    static let featured: Set<String> = ["dyno:clipboard", "dyno:menu", "dyno:calendar", "dyno:notes", "dyno:snippet", "dyno:dictate", "dyno:screentext", "dyno:settings"]

    static func entries(_ services: LauncherServices) -> [CatalogEntry] { pages(services) + island(services) + system(services) + settings(services) + windows(services) }

    private static func page(_ services: LauncherServices, _ id: String, _ title: String, _ symbol: String, _ keywords: [String], subtitle: String = "", _ open: @escaping @MainActor () -> Void) -> CatalogEntry {
        services.command("dyno:\(id)", title, .symbol(symbol), subtitle: subtitle, keywords: keywords) { [LauncherAction("Open", symbol, after: .stay) { open() }] }
    }
    private static func pages(_ services: LauncherServices) -> [CatalogEntry] {
        let model = services.model
        return [
            page(services, "clipboard", "Clipboard history", "doc.on.clipboard", ["paste", "copied"]) { model.open(.clipboard, keepingQuery: false) },
            page(services, "files", "Search files", "doc.text.magnifyingglass", ["find", "documents"]) { model.open(.files, keepingQuery: false) },
            page(services, "emoji", "Emoji and symbols", "face.smiling", ["character", "special"]) { model.open(.emoji, keepingQuery: false) },
            page(services, "windows", "Switch windows", "macwindow.on.rectangle", ["open windows"]) { model.push("Windows", WindowsSource(services: services)) },
            page(services, "menu", "Search menu items", "filemenu.and.selection", ["menu bar", "command"], subtitle: "Of the app in front") { model.push("Menu items", MenuSource(services: services)) },
            page(services, "calendar", "Upcoming events", "calendar", ["calendar", "meetings", "schedule", "join"]) { model.push("Calendar", CalendarSource(services: services)) },
            page(services, "notes", "Search notes and tasks", "note.text", ["checklist", "scratchpad", "to-do"]) { model.push("Notes", NotesSource(services: services)) },
            page(services, "dictate", "Dictate", "mic", ["speech", "voice", "transcribe"], subtitle: "On this Mac") { DictationPage.open(services) },
            page(services, "screentext", "Find text in screenshots", "text.viewfinder", ["ocr", "images", "recognise"]) { model.push("Screenshots", ScreenshotSource(services: services)) },
            services.command("dyno:grabtext", "Copy text from the screen", .symbol("text.viewfinder"), subtitle: "Drag over an area", keywords: ["ocr", "capture", "recognise"]) { [LauncherAction("Choose an area", "viewfinder") { try await ScreenText.captureArea(services) }] },
            page(services, "uninstall", "Uninstall an app", "trash", ["remove", "delete", "leftovers"]) { model.push("Uninstall", UninstallPicker(services: services)) },
            page(services, "snippet", "New snippet", "text.badge.plus", ["create", "text expansion"]) { services.edit(Snippet?.none) },
            page(services, "quicklink", "New quicklink", "link.badge.plus", ["create", "bookmark", "url"]) { services.edit(Quicklink?.none) },
            page(services, "aicommand", "New AI command", "sparkles", ["create", "prompt"]) { services.chat.edit(nil, services) },
            page(services, "layout", "Save window layout", "rectangle.3.group", ["windows", "arrange"]) { services.saveLayout() },
            page(services, "settings", "Launcher settings", "gearshape", ["preferences", "options", "shortcut"]) { services.openSettings() },
            page(services, "mcp", "Local MCP server", "cpu", ["claude", "codex", "antigravity", "ai", "tools", "agent"]) { services.openSettings(.mcp) },
            page(services, "export", "Export launcher data", "square.and.arrow.up", ["backup", "snippets"]) { services.exportLibrary() },
            page(services, "import", "Import launcher data", "square.and.arrow.down", ["restore", "snippets"]) { services.importLibrary() },
            page(services, "sync", "Sync now", "arrow.triangle.2.circlepath", ["folder", "macs"]) {
                if services.preferences.syncFolder == nil { services.openSettings(.sync) } else { services.syncNow(); model.report("Syncing with your folder.") }
            }
        ]
    }

    private static func island(_ services: LauncherServices) -> [CatalogEntry] {
        let store = services.store
        func run(_ id: String, _ title: String, _ symbol: String, _ keywords: [String] = [], _ action: @escaping @MainActor () async throws -> Void) -> CatalogEntry {
            services.command("island:\(id)", title, .symbol(symbol), kind: "Island", keywords: keywords) { [LauncherAction(title, symbol, run: action)] }
        }
        let tabs = IslandTab.allCases.map { tab in run("open.\(tab.rawValue)", (tab == .overview ? "Dashboard" : tab.title) + " on the island", tab.symbol, ["island"]) { services.openIsland(tab) } }
        return tabs + [
            run("focus", "Start or pause focus", "circle.dotted.circle", ["pomodoro", "session"]) { store.focusAction("toggle") },
            run("focus.skip", "Skip to the next focus phase", "forward.end", ["pomodoro", "break"]) { store.focusAction("skip") },
            run("eyebreak", "Take an eye break now", "eye", ["20-20-20", "rest", "posture", "lookaway"]) { store.startEyeBreakNow() },
            run("open.breaks", "Smart eye breaks on the island", "eye", ["island", "20-20-20", "posture"]) { store.focusSubtab = .breaks; services.openIsland(.focus) },
            run("open.timers", "Timers on the island", "timer", ["island", "countdown", "stopwatch"]) { store.focusSubtab = .timers; services.openIsland(.focus) },
            run("play", "Play or pause", "playpause", ["music", "media"]) { await store.media.command("toggle"); if let error = store.media.error { throw DynoError(error) } },
            run("next", "Next track", "forward", ["music", "media", "skip"]) { await store.media.command("next"); if let error = store.media.error { throw DynoError(error) } },
            services.command("island:timer", "Start a timer", .symbol("timer"), kind: "Island", keywords: ["countdown", "alarm"]) {
                [LauncherAction("Set up", "timer", after: .stay) {
                    services.model.push("Start a timer", form: FormModel([FormField(id: "minutes", kind: .line, label: "Minutes", value: "10"), FormField(id: "name", kind: .line, label: "Name", placeholder: "Tea")], button: "Start") { values in
                        guard let minutes = Double((values["minutes"] ?? "").replacingOccurrences(of: ",", with: ".")), minutes > 0, minutes <= 1440 else { throw DynoError("Enter between 1 and 1440 minutes.") }
                        store.addTimer(name: values["name"] ?? "", minutes: minutes)
                        services.model.hide()
                    })
                }]
            },
            services.command("island:task", "Add a task", .symbol("checklist"), kind: "Island", keywords: ["to-do", "note", "checklist"], takesText: { text in LauncherAction("Add", "plus") { store.addTask(text); services.controller.show(notice: "Added “\(text)” to your tasks.") } }) {
                [LauncherAction("Write", "plus", after: .stay) { services.ask("Add a task", [.init(name: "Task", fallback: nil)], button: "Add") { values in store.addTask(values["Task"] ?? "") } }]
            }
        ]
    }

    private static func system(_ services: LauncherServices) -> [CatalogEntry] {
        func run(_ id: String, _ title: String, _ symbol: String, _ keywords: [String] = [], confirm: LauncherAction.Confirmation? = nil, _ action: @escaping @MainActor () async throws -> Void) -> CatalogEntry {
            services.command("system:\(id)", title, .symbol(symbol), kind: "System", keywords: keywords) { [LauncherAction(title, symbol, confirmation: confirm, run: action)] }
        }
        func systemEvents(_ text: String) -> @MainActor () async throws -> Void { { try await ProcessRunner.appleScript("tell application \"System Events\" to \(text)") } }
        let audio = services.store.system
        return [
            run("lock", "Lock the screen", "lock", ["secure"]) { try SystemActions.lock() },
            run("sleep", "Sleep", "moon.zzz", ["suspend"]) { try await SystemActions.power("sleepnow") },
            run("displaysleep", "Turn displays off", "display", ["screen", "sleep"]) { try await SystemActions.power("displaysleepnow") },
            run("screensaver", "Start the screen saver", "sparkles.tv", []) { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")) },
            run("logout", "Log out…", "rectangle.portrait.and.arrow.right", ["sign out"], confirm: .init(title: "Log out?", detail: "Apps close first and may ask you to save.", button: "Log out"), systemEvents("log out")),
            run("restart", "Restart…", "arrow.clockwise.circle", ["reboot"], confirm: .init(title: "Restart this Mac?", detail: "Apps close first and may ask you to save.", button: "Restart"), systemEvents("restart")),
            run("shutdown", "Shut down…", "power", ["turn off"], confirm: .init(title: "Shut down this Mac?", detail: "Apps close first and may ask you to save.", button: "Shut down"), systemEvents("shut down")),
            run("trash.empty", "Empty the Trash…", "trash", ["delete", "bin"], confirm: .init(title: "Empty the Trash?", detail: "Everything in the Trash is deleted for good.", button: "Empty Trash")) { try await ProcessRunner.appleScript("tell application \"Finder\" to empty trash") },
            run("trash.open", "Open the Trash", "trash.circle", ["bin"]) { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")) },
            run("quitall", "Quit all apps…", "xmark.circle", ["close"], confirm: .init(title: "Quit all open apps?", detail: "Every app is asked to quit, except Finder and Dyno. Apps with unsaved changes will ask you first.", button: "Quit all")) { SystemActions.quitAll() },
            run("hideall", "Hide all windows", "eye.slash", ["desktop"]) { for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular { app.hide() } },
            run("appearance", "Switch light or dark mode", "circle.lefthalf.filled", ["theme", "dark mode", "appearance"], systemEvents("tell appearance preferences to set dark mode to not dark mode")),
            run("eject", "Eject all disks", "eject", ["usb", "unmount", "drive"]) { try SystemActions.ejectAll() },
            run("mute", "Mute or unmute the sound", "speaker.slash", ["volume", "silent"]) { try await ProcessRunner.appleScript("set volume output muted (not (output muted of (get volume settings)))") },
            run("volume.up", "Volume up", "speaker.wave.3", ["louder", "sound"]) { audio.refresh(); try SystemActions.volume(audio, 0.1) },
            run("volume.down", "Volume down", "speaker.wave.1", ["quieter", "sound"]) { audio.refresh(); try SystemActions.volume(audio, -0.1) },
            run("microphone", "Mute or unmute the microphone", "mic.slash", ["input"]) {
                audio.refresh()
                guard audio.hasMicrophoneControl else { throw DynoError("This microphone cannot be muted by software.") }
                audio.toggleMicrophone()
                if let error = audio.error { throw DynoError(error) }
                services.controller.show(notice: audio.microphoneMuted ? "Microphone muted" : "Microphone on")
            },
            run("downloads", "Open Downloads", "arrow.down.circle", ["folder"]) { if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first { NSWorkspace.shared.open(url) } }
        ]
    }

    private static let panes: [(id: String, title: String, symbol: String, address: String, words: [String])] = [
        ("wifi", "Wi-Fi settings", "wifi", "com.apple.wifi-settings-extension", ["network", "internet"]), ("bluetooth", "Bluetooth settings", "wave.3.right", "com.apple.BluetoothSettings", ["devices"]),
        ("network", "Network settings", "network", "com.apple.Network-Settings.extension", ["vpn", "dns"]), ("sound", "Sound settings", "speaker.wave.2", "com.apple.Sound-Settings.extension", ["audio", "output"]),
        ("displays", "Display settings", "display", "com.apple.Displays-Settings.extension", ["screen", "resolution"]), ("battery", "Battery settings", "battery.75percent", "com.apple.Battery-Settings.extension", ["power", "energy"]),
        ("keyboard", "Keyboard settings", "keyboard", "com.apple.Keyboard-Settings.extension", ["shortcuts", "input"]), ("notifications", "Notification settings", "bell", "com.apple.Notifications-Settings.extension", ["alerts"]),
        ("privacy", "Privacy and security settings", "hand.raised", "com.apple.settings.PrivacySecurity.extension", ["permissions", "accessibility"]), ("storage", "Storage settings", "internaldrive", "com.apple.settings.Storage", ["disk", "space"]),
        ("update", "Software update", "arrow.down.app", "com.apple.Software-Update-Settings.extension", ["macos", "upgrade"]), ("login", "Login items", "person.badge.key", "com.apple.LoginItems-Settings.extension", ["startup", "background"])
    ]
    private static func settings(_ services: LauncherServices) -> [CatalogEntry] {
        panes.map { pane in
            services.command("pane:\(pane.id)", pane.title, .symbol(pane.symbol), kind: "macOS", keywords: pane.words + ["system settings"]) { [LauncherAction("Open", "gearshape") { try LauncherServices.open("x-apple.systempreferences:\(pane.address)") }] }
        }
    }
    static func windows(_ services: LauncherServices) -> [CatalogEntry] {
        func run(_ id: String, _ title: String, _ symbol: String, _ action: @escaping @MainActor () throws -> Void) -> CatalogEntry {
            services.command("window:\(id)", title, .symbol(symbol), kind: "Window", keywords: ["window", "arrange"]) { [LauncherAction(title, symbol) { try await Task.sleep(for: .milliseconds(60)); try action() }] }
        }
        return WindowTile.allCases.map { placement in run(placement.rawValue, placement.title, placement.symbol) { try services.windows.place(placement, gap: services.preferences.windowGap) } } + [
            run("nextdisplay", "Move to the next display", "arrow.right.square") { try services.windows.moveToNextDisplay() },
            run("restore", "Put the window back", "arrow.uturn.backward") { try services.windows.restore() }
        ]
    }
}

private extension WindowTile {
    var symbol: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"; case .rightHalf: return "rectangle.righthalf.filled"; case .topHalf: return "rectangle.tophalf.filled"; case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"; case .topRight: return "rectangle.inset.topright.filled"; case .bottomLeft: return "rectangle.inset.bottomleft.filled"; case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .firstThird, .firstTwoThirds: return "rectangle.leadingthird.inset.filled"; case .centerThird: return "rectangle.center.inset.filled"; case .lastThird, .lastTwoThirds: return "rectangle.trailingthird.inset.filled"
        case .maximize: return "rectangle.fill"; case .almostMaximize: return "rectangle.inset.filled"; case .center: return "square.dashed.inset.filled"
        case .larger: return "plus.rectangle"; case .smaller: return "minus.rectangle"
        }
    }
}

@MainActor enum SystemActions {
    /// macOS has no public call for locking at once. This one comes with the login framework.
    static func lock() throws {
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY), let symbol = dlsym(library, "SACLockScreenImmediate") else { throw DynoError("Locking is not available on this macOS version. Use Control–Command–Q.") }
        _ = unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)()
    }
    static func power(_ command: String) async throws {
        let result = try await ProcessRunner.run("/usr/bin/pmset", [command])
        if result.status != 0 { throw DynoError("macOS refused: \((result.errors + result.output).trimmingCharacters(in: .whitespacesAndNewlines))") }
    }
    static func quitAll() {
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.bundleIdentifier != "com.apple.finder" && app != .current { app.terminate() }
    }
    static func ejectAll() throws {
        let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey]
        let disks = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? []).filter { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.volumeIsLocal == true else { return false }
            return values.volumeIsEjectable == true || values.volumeIsRemovable == true || values.volumeIsInternal == false
        }
        guard !disks.isEmpty else { throw DynoError("No disks to eject.") }
        var failed: [String] = []
        for disk in disks { do { try NSWorkspace.shared.unmountAndEjectDevice(at: disk) } catch { failed.append(disk.lastPathComponent) } }
        if !failed.isEmpty { throw DynoError("Still in use: \(failed.joined(separator: ", ")).") }
    }
    static func volume(_ audio: SystemService, _ change: Float) throws {
        guard audio.hasVolumeControl else { throw DynoError("This output’s volume cannot be set by software.") }
        audio.setVolume(audio.volume + change)
        if let error = audio.error { throw DynoError(error) }
    }
}
