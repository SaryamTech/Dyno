import AppKit
import DynoCore
import SwiftUI

/// Draws every screen offscreen with made-up content. Usage: RenderDesign <folder> [main | welcome]. “main” leaves out the small island variants, “welcome” draws only the first start, “glass” shows real windows for a moment, because only the window server can draw glass.
@main struct DesignRender {
    @MainActor static func main() async throws {
        // It writes and clears Dyno's data, so it needs a folder of its own.
        guard DynoFolders.override != nil else { print("Run this with scripts/render-design.sh."); exit(2) }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mainOnly = CommandLine.arguments.contains("main")
        if !CommandLine.arguments.contains("glass") { try await renderWelcome(folder) }
        if CommandLine.arguments.contains("welcome") { return }
        if CommandLine.arguments.contains("glass") { try await renderGlass(folder); exit(0) }
        try Fixtures.writeClipboard()
        for appearance in [IslandAppearance.dark, .light] {
            NSApp.appearance = appearance.nsAppearance
            let store = try Fixtures.store(appearance)
            let services = LauncherServices(store: store, appFolders: ["/System/Applications"], spotlight: standInSpotlight())
            // The second appearance starts like the first: nothing used yet.
            services.library.forgetAllUse()
            try await renderIsland(store, services, folder, mainOnly)
            try await renderLauncher(store, services, folder)
        }
    }

    /// Pictures must not change the keyboard shortcuts of the Mac that draws them, or the record a running Dyno keeps of them.
    @MainActor private static func standInSpotlight() -> SpotlightQuiet? {
        RunningCopy(process: getpid()).map { SpotlightQuiet(claims: SpotlightClaims(system: StandInHotkeys(), file: DynoFolders.support.appendingPathComponent("spotlight.json")), copy: $0) { _, _ in {} } }
    }

    // MARK: Glass

    private struct Grounds: View {
        var body: some View {
            HStack(spacing: 0) {
                Color.white
                Color.black
                LinearGradient(colors: [.blue, .orange, .green], startPoint: .topLeading, endPoint: .bottomTrailing)
                Color.white.overlay(Text(String(repeating: "Lorem ipsum dolor sit amet ", count: 200)).foregroundStyle(.black)).clipped()
            }
        }
    }
    @MainActor private static func renderGlass(_ folder: URL) async throws {
        for appearance in [IslandAppearance.dark, .light] {
            NSApp.appearance = appearance.nsAppearance
            let store = try Fixtures.store(appearance), services = LauncherServices(store: store, appFolders: ["/System/Applications"], spotlight: standInSpotlight())
            store.state.preferences.launcher.clipboardPaused = true
            services.library.edit { $0.snippets = Fixtures.snippets }
            services.apps.refresh(); services.apply()
            for _ in 0..<200 where services.apps.apps.count < 20 { try await Task.sleep(for: .milliseconds(20)) }
            let model = services.model
            for (name, frosting, liquid) in [("clearest", 0.0, true), ("normal", Preferences().frosting, true), ("frosted", 1, true), ("before-26", Preferences().frosting, false)] {
                DynoGlass.usesLiquidGlass = liquid
                store.state.preferences.frosting = frosting
                model.didHide(); model.willShow(); model.query = "cal"
                try await Task.sleep(for: .milliseconds(100))
                try await live(LauncherView(model: model), LauncherController.size, Grounds(), store, folder, "glass-launcher-\(name)")
            }
            DynoGlass.usesLiquidGlass = true
            store.toast = nil
            model.didHide(); model.willShow(); model.toggleDrawer()
            try await Task.sleep(for: .milliseconds(100))
            try await live(LauncherView(model: model), LauncherController.size, Grounds(), store, folder, "glass-launcher-drawer")
            model.didHide()
            store.state.preferences.frosting = Preferences().frosting
            for (name, tab, notch) in [("overview", IslandTab.overview, 180.0), ("settings", .settings, 0), ("focus", .focus, 0)] {
                store.tab = tab; store.expanded = true; store.now = Fixtures.now; store.monitor.preview(); store.media.track = Fixtures.track(paused: false)
                store.metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleHeight: 900, physicalNotchWidth: notch, safeTop: notch > 0 ? 34 : 0, floating: false, compactWidth: 220, expanded: true, hovering: false, hasClock: false, layout: store.islandLayout)
                let island = IslandView().environmentObject(store.media).environmentObject(store.system).environmentObject(store.calendar).environment(\.launcher, services)
                try await live(island, store.metrics.frame.size, Grounds(), store, folder, "glass-island-\(name)")
                if tab == .overview { try await live(island, store.metrics.frame.size, WelcomeScene(moves: false), store, folder, "island-glass") }
            }
            model.didHide(); model.willShow()
            try await Task.sleep(for: .milliseconds(100))
            try await live(LauncherView(model: model), LauncherController.size, WelcomeScene(moves: false), store, folder, "launcher-glass")
        }
    }
    /// Photographs two windows of this program, the view and what lies behind it. No other window is in the picture, so macOS asks for no permission.
    @MainActor private static func live(_ view: some View, _ size: CGSize, _ ground: some View, _ store: DynoStore, _ folder: URL, _ name: String) async throws {
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let screen = NSScreen.main, let symbol = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImageFromArray") else { throw CocoaError(.featureUnsupported) }
        let area = CGRect(x: (screen.frame.midX - size.width / 2 - 30).rounded(), y: (screen.frame.midY - size.height / 2 - 30).rounded(), width: size.width + 60, height: size.height + 60)
        let windows = [(AnyView(ground), area), (AnyView(DynoThemedRoot { view }), area.insetBy(dx: 30, dy: 30))].enumerated().map { index, part in
            let window = NSPanel(contentRect: part.1, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = index == 1
            window.level = .init(NSWindow.Level.floating.rawValue + index); window.appearance = store.state.preferences.appearance.nsAppearance
            let hosting = NSHostingView(rootView: part.0.environmentObject(store)); hosting.sizingOptions = []
            window.contentView = hosting; window.setFrame(part.1, display: true); window.orderFrontRegardless()
            window.makeFirstResponder(nil)
            return window
        }
        try await Task.sleep(for: .milliseconds(450))
        var numbers = windows.reversed().map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        let image = unsafeBitCast(symbol, to: Capture.self)(CGRect(x: area.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height), CFArrayCreate(nil, &numbers, numbers.count, nil), 0)?.takeRetainedValue()
        for window in windows { window.orderOut(nil); window.contentView = nil }
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        let file = folder.appendingPathComponent("\(name)-\(store.state.preferences.appearance.rawValue).png")
        try png.write(to: file)
        print(file.path)
    }

    // MARK: Welcome

    /// It looks the same in light and dark. Without motion the picture shows its last moment.
    @MainActor private static func renderWelcome(_ folder: URL) async throws {
        let store = try Fixtures.store(.dark), services = LauncherServices(store: store, appFolders: [], spotlight: standInSpotlight())
        store.state.preferences.reduceMotion = true
        for (name, step, occasion) in [("hello", WelcomeView.Step.hello, WelcomeView.Occasion.first), ("new-terms", .hello, .newTerms), ("updated", .hello, .updated), ("install", .install, .first), ("terms", .terms, .first), ("ready", .ready, .first)] {
            try await save(WelcomeView(launcher: services, occasion: occasion, close: {}, step: step), WelcomeScene.size, store, folder, "welcome-\(name)")
        }
    }

    // MARK: Island

    @MainActor private static func renderIsland(_ store: DynoStore, _ services: LauncherServices, _ folder: URL, _ mainOnly: Bool) async throws {
        var scenarios: [(String, IslandTab, Bool, Bool)] = IslandTab.allCases.map { ($0.rawValue, $0, true, false) } + [("controls", .overview, true, false), ("onboarding", .overview, true, false), ("idle", .overview, false, false)]
        if !mainOnly {
            scenarios += [
                ("settings-blue", .settings, true, false), ("focus-blue", .focus, true, false), ("weather-custom", .weather, true, false), ("notes-custom", .notes, true, false),
                ("hover", .overview, false, true), ("idle-playing", .overview, false, false), ("idle-paused", .overview, false, false),
                ("floating-playing", .overview, false, false), ("floating-paused", .overview, false, false),
                ("idle-hover-playing", .overview, false, true), ("idle-hover-paused", .overview, false, true),
                ("floating-hover-playing", .overview, false, true), ("floating-hover-paused", .overview, false, true),
                ("timer-idle", .overview, false, false), ("timer-hover", .overview, false, true)
            ]
        }
        for (name, tab, expanded, hovering) in scenarios {
            store.state.preferences.onboardingComplete = name != "onboarding"
            store.state.preferences.accentColor = name.hasSuffix("-blue") ? AccentPreset.blue.color : name.hasSuffix("-custom") ? AccentColor(hex: 0x18A999) : .hotRed
            store.tab = tab
            store.showingControls = name == "controls"
            store.expanded = expanded
            store.now = Fixtures.now // Opening sets the clock.
            store.monitor.preview()
            store.hovering = hovering
            store.state.timers = []
            if name.hasPrefix("timer-") {
                var timer = Countdown(name: "Tea", duration: 300)
                timer.start(at: store.now.addingTimeInterval(-45))
                store.state.timers = [timer]
            }
            store.media.track = expanded || name.hasPrefix("idle-") || name.hasPrefix("floating-") ? Fixtures.track(paused: name.hasSuffix("paused")) : nil
            let metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleHeight: 900, physicalNotchWidth: 180, safeTop: 34, floating: name.hasPrefix("floating-"), compactWidth: 220, expanded: expanded, hovering: hovering, hasClock: store.nextTimer != nil, layout: store.islandLayout)
            store.metrics = metrics
            let view = IslandView().environmentObject(store.media).environmentObject(store.system).environmentObject(store.calendar).environment(\.launcher, services)
            try await save(view, metrics.frame.size, store, folder, "island-\(name)")
        }
        store.state.preferences.onboardingComplete = true
    }

    // MARK: Launcher

    @MainActor private static func renderLauncher(_ store: DynoStore, _ services: LauncherServices, _ folder: URL) async throws {
        let model = services.model
        store.calendar.events = Fixtures.events(from: Date())
        // Paused, so that nothing from the real clipboard is recorded.
        store.state.preferences.launcher.clipboardPaused = true
        store.state.preferences.launcher.extensionsEnabled = true
        services.library.edit { library in
            library.snippets = Fixtures.snippets
            library.configure("dyno:clipboard") { $0.favourite = true; $0.alias = "cb" }
            library.configure("dyno:grabtext") { $0.favourite = true }
        }
        services.apps.refresh()
        services.apply()
        for _ in 0..<200 where services.apps.apps.count < 20 { try await Task.sleep(for: .milliseconds(20)) }
        func shot(_ name: String, _ tab: LauncherTab = .all, _ query: String = "", settle: Double = 0.05, _ prepare: () -> Void = {}) async throws {
            model.didHide()
            model.willShow()
            if tab != .all { model.open(tab) }
            model.query = query
            prepare()
            try await Task.sleep(for: .seconds(settle))
            try await save(LauncherView(model: model), LauncherController.size, store, folder, "launcher-\(name)")
        }
        /// Opens a page by its identifier. Running the first search result could start a real app.
        func open(_ id: String) {
            guard id.hasPrefix("dyno:") || id.hasPrefix("extension:"), let item = services.entry(id)?.item, let action = item.actions().first else { return }
            model.perform(action, for: item)
        }

        try await shot("home")
        try await shot("search", .all, "cal")
        try await shot("answer", .all, "18.5% of 2400")
        try await shot("currency", .all, "120 usd in inr")
        try await shot("actions", .all, "clipboard") { model.toggleDrawer() }
        try await shot("confirm", .all, "empty the trash") { if let item = services.entry("system:trash.empty")?.item, let action = item.actions().first, action.confirmation != nil { model.perform(action, for: item) } }
        try await shot("apps", .apps)
        try await shot("files", .files)
        try await shot("clipboard", .clipboard)
        store.state.preferences.launcher.clipboardEnabled = false
        try await shot("clipboard-off", .clipboard)
        store.state.preferences.launcher.clipboardEnabled = true
        try await shot("snippets", .snippets)
        try await shot("emoji", .emoji)
        try await shot("windows", .windows)
        try await shot("ask-setup", .ask)
        try await shot("calendar", settle: 0.2) { open("dyno:calendar") }
        try await shot("form", settle: 0.2) { open("dyno:snippet") }
        for section in LauncherSettingsView.Section.allCases { try await shot("settings-\(section.rawValue)") { model.push("Launcher settings", view: LauncherSettingsView(services: services, section: section).environmentObject(services.library).environmentObject(services.clipboard)) } }
        store.state.preferences.launcher.chat.service = .anthropic
        try await shot("ask", .ask, "Why is the sky blue?")
        let talk = Conversation()
        talk.messages = Fixtures.talk
        try await shot("ask-answer") { services.chat.open(talk, services) }
        store.state.preferences.launcher.chat.service = nil

        let package = try ExtensionPackage.read(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Examples/Extensions/reading-list"))
        try await shot("extension-trust") { services.extensions.askForTrust(package, update: false) }
        try ExtensionStorage("reading-list").set("item:links", Fixtures.links)
        services.preferences.extensions = [ExtensionGrant(folder: package.folder.path, digest: package.digest)]
        for _ in 0..<100 where services.entry("extension:reading-list:list") == nil { try await Task.sleep(for: .milliseconds(20)) }
        try await shot("extension", settle: 0.6) { open("extension:reading-list:list") }
        model.didHide()
    }

    // MARK: Drawing

    @MainActor private static func save(_ view: some View, _ size: CGSize, _ store: DynoStore, _ folder: URL, _ name: String) async throws {
        let appearance = store.state.preferences.appearance
        let hosting = NSHostingView(rootView: DynoThemedRoot { view.frame(width: size.width, height: size.height) }.environmentObject(store))
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = appearance.nsAppearance
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        // Twice the size, whatever display is connected.
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = size
        window.effectiveAppearance.performAsCurrentDrawingAppearance { hosting.cacheDisplay(in: hosting.bounds, to: bitmap) }
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        let file = folder.appendingPathComponent("\(name)-\(appearance.rawValue).png")
        try png.write(to: file)
        print(file.path)
        window.contentView = nil
    }
}

/// Everything shown in the pictures. None of it comes from the user's data.
@MainActor private enum Fixtures {
    static let now = Date(timeIntervalSince1970: 1793422800)
    static let snippets = [
        Snippet(name: "Email signature", text: "Best wishes,\nAsha", keyword: ";sig"), Snippet(name: "Meeting notes", text: "# {argument name=\"Topic\"}\n{date}\n\nDecisions\n- {cursor}", keyword: ";mtg"),
        Snippet(name: "Support reply", text: "Thank you for writing. I will look into it today and get back to you.", keyword: ";thx")
    ]
    static let talk = [
        ChatMessage(role: .user, text: "Why is the sky blue?"),
        ChatMessage(role: .assistant, text: "Sunlight contains all colours. Air scatters **short wavelengths** far more than long ones, so blue light reaches you from every direction.\n\n- At noon the path through the air is short, and blue dominates.\n- At sunset the path is long. Most blue is scattered away, and red is left.\n\n`scattering ∝ 1 / wavelength⁴`")
    ]
    static let links = #"[{"title":"How paper is made","address":"https://example.com/paper","note":"For the weekend","read":false},{"title":"A short history of tea","address":"https://example.org/tea","note":"","read":false},{"title":"Notes on typography","address":"https://example.net/type","note":"","read":true}]"#

    static func track(paused: Bool) -> YouTubeState { YouTubeState(title: "A little space to think", author: "Sample playback · design fixture", paused: paused, position: 76, duration: 240, url: "https://www.youtube.com") }
    static func events(from now: Date) -> [UpcomingEvent] {
        [
            UpcomingEvent(id: "1", title: "Design review", start: now.addingTimeInterval(1500), end: now.addingTimeInterval(3300), calendar: "Work", meetingURL: URL(string: "https://meet.google.com/abc")),
            UpcomingEvent(id: "2", title: "Tea with the hardware team", start: now.addingTimeInterval(9000), end: now.addingTimeInterval(10800), calendar: "Work", meetingURL: nil),
            UpcomingEvent(id: "3", title: "Dentist", start: now.addingTimeInterval(90000), end: now.addingTimeInterval(93600), calendar: "Home", meetingURL: nil)
        ]
    }
    static func store(_ appearance: IslandAppearance) throws -> DynoStore {
        let store = DynoStore(preview: true)
        store.state.preferences.appearance = appearance
        store.state.preferences.onboardingComplete = true
        store.state.preferences.reduceMotion = true
        store.state.preferences.glass = CommandLine.arguments.contains("glass") // Offscreen pictures cannot show it.
        store.state.preferences.launcher.clipboardEnabled = true
        store.media.connected = true
        store.now = now
        store.state.notes = "A little space for the next good idea."
        store.state.checklist = [ChecklistItem(title: "Make time for a short break", done: true), ChecklistItem(title: "Order more tea")]
        store.state.focus.task = "Design review"
        store.state.focus.toggle(at: store.now.addingTimeInterval(-5100))
        store.state.focus.tick(at: store.now.addingTimeInterval(-3600))
        store.state.focus.resetCycle()
        store.state.focus.toggle(at: store.now.addingTimeInterval(-600))
        store.state.focus.toggle(at: store.now)
        store.calendar.eventsAllowed = true
        store.calendar.events = events(from: store.now)
        store.system.battery = 82
        store.system.volume = 0.45
        store.system.hasVolumeControl = true
        store.system.hasMicrophoneControl = true
        store.system.outputName = "MacBook Pro Speakers"
        let weather = """
        {"current":{"time":"2026-10-31T12:00","temperature_2m":18.5,"relative_humidity_2m":65,"is_day":1,"weather_code":61,"wind_speed_10m":12},"hourly":{"time":["2026-10-31T12:00","2026-10-31T13:00","2026-10-31T14:00","2026-10-31T15:00","2026-10-31T16:00","2026-10-31T17:00","2026-10-31T18:00","2026-10-31T19:00"],"temperature_2m":[18.5,19,19.4,18.8,17.5,16.1,15.2,14.6],"weather_code":[61,61,3,2,2,3,61,61],"precipitation_amount":[0.8,0.4,0,0,0,0,0.3,0.6],"precipitation_period_hours":[1,1,1,1,1,1,1,1],"daylight":[true,true,true,true,true,false,false,false]},"daily":{"time":["2026-10-31","2026-11-01","2026-11-02","2026-11-03","2026-11-04"],"weather_code":[61,3,0,2,61],"temperature_2m_max":[20,17,16,15,14],"temperature_2m_min":[12,10,7,8,9]},"timezone":"Europe/London","provider":"metNorway","attribution":{"serviceName":"MET Norway","legalPageURL":"https://api.met.no/doc/License","licenseURL":"https://creativecommons.org/licenses/by/4.0/"}}
        """
        store.state.locations = [WeatherLocation(id: 1, name: "London", latitude: 51.5, longitude: -0.12)]
        store.state.weatherCache["1"] = WeatherCache(forecast: try JSONDecoder().decode(WeatherForecast.self, from: Data(weather.utf8)), fetchedAt: store.now)
        return store
    }
    /// The files Dyno reads at start: clipboard items and exchange rates.
    static func writeClipboard() throws {
        var timeline = ClipboardTimeline()
        let now = Date(), notes = ClipboardEntry.Source(bundle: "com.apple.Notes", name: "Notes"), safari = ClipboardEntry.Source(bundle: "com.apple.Safari", name: "Safari")
        let texts: [(String, ClipboardEntry.Source, Double)] = [
            ("Room 204, second floor", notes, 90000), ("https://example.org/tea", safari, 5400), ("#18A999", notes, 3600), ("Shopping: oats, lemons, oolong tea, candles", notes, 1500),
            ("The meeting moved to three o’clock. Please bring the printed samples and the two spare cables, and leave ten minutes for questions at the end.", notes, 240)
        ]
        for (text, source, age) in texts { timeline.insert(ClipboardEntry(kind: ClipboardEntry.kind(ofText: text), text: text, digest: text, bytes: text.utf8.count, source: source, at: now.addingTimeInterval(-age))) }
        if let room = timeline.entries.last { timeline.togglePin(room.id) }
        try DynoFolders.writePrivate(JSONEncoder().encode(timeline), to: DynoFolders.support.appendingPathComponent("Clipboard/history.json"))
        let rates = CurrencyRates(date: "2026-10-30", perEuro: ["USD": 1.1, "INR": 99, "GBP": 0.86])
        let saved = try JSONSerialization.data(withJSONObject: ["rates": JSONSerialization.jsonObject(with: JSONEncoder().encode(rates)), "fetchedAt": now.timeIntervalSinceReferenceDate])
        try DynoFolders.writePrivate(saved, to: DynoFolders.support.appendingPathComponent("Launcher/rates.json"))
    }
}
