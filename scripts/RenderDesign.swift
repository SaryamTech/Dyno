import AppKit
import DynoCore
import SwiftUI

/// Draws every screen offscreen with made-up content. Usage: RenderDesign <folder> [main | welcome | glass | page]. “main” leaves out the small island variants, “welcome” draws only the first start, “glass” shows real windows for a moment, because only the window server can draw glass, and “page” makes the pictures of the README in the same way.
@main struct DesignRender {
    @MainActor static func main() async throws {
        // It writes and clears Dyno's data, so it needs a folder of its own.
        guard DynoFolders.override != nil else { print("Run this with scripts/render-design.sh."); exit(2) }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mainOnly = CommandLine.arguments.contains("main")
        if CommandLine.arguments.contains("page") { try await renderPage(folder); exit(0) }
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
            }
        }
    }

    // MARK: Pictures for the README

    /// One window of a picture. The place counts from the top left corner.
    private struct Layer {
        var view: AnyView
        var frame: CGRect
        var shadow = false
    }
    @MainActor private static func renderPage(_ folder: URL) async throws {
        try Fixtures.writeClipboard()
        for appearance in [IslandAppearance.dark, .light] {
            NSApp.appearance = appearance.nsAppearance
            let dark = appearance == .dark
            let store = try Fixtures.store(appearance), services = LauncherServices(store: store, appFolders: ["/System/Applications"], spotlight: standInSpotlight())
            let notch = CGSize(width: 180, height: 32)

            func island(_ store: DynoStore, expanded: Bool, notched: Bool = true, hovering: Bool = false) -> (AnyView, CGSize) {
                store.expanded = expanded; store.hovering = hovering; store.toast = nil
                store.metrics = IslandMetrics.make(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleHeight: 900, physicalNotchWidth: notched ? notch.width : 0, safeTop: notched ? notch.height : 0, floating: false, compactWidth: 220, expanded: expanded, hovering: hovering, hasClock: store.nextTimer != nil || store.state.focus.clock.isRunning, layout: store.islandLayout)
                // The closed island is solid, as in the app.
                let view = DynoThemedRoot(glassy: { $0.expanded }) { IslandView() }.environmentObject(store).environmentObject(store.media).environmentObject(store.system).environmentObject(store.calendar).environment(\.launcher, services)
                return (AnyView(view), store.metrics.frame.size)
            }
            /// The top of a display, with an island in its middle.
            func display(_ size: CGSize, _ island: (AnyView, CGSize), notched: Bool = true, floor: CGFloat, _ name: String) async throws {
                let edge = notched ? 14.0 : 0, frame = CGRect(x: (size.width - island.1.width) / 2, y: edge + (notched ? 0 : 18), width: island.1.width, height: island.1.height)
                var layers = [Layer(view: AnyView(PageWallpaper(dark: dark, floor: floor)), frame: CGRect(origin: .zero, size: size)), Layer(view: island.0, frame: frame)]
                if notched { layers.append(Layer(view: AnyView(DisplayEdge(notch: notch, edge: edge, whole: false)), frame: CGRect(origin: .zero, size: size))) }
                try await photograph(layers, size, corner: 22, width: min(size.width * 2, 1280), folder, "\(name)-\(appearance.rawValue)")
            }

            // The closed island. Each picture has a store of its own.
            let small = CGSize(width: 480, height: 150)
            for name in ["resting", "music", "timer", "focus", "hover", "no-notch"] {
                let own = try Fixtures.store(appearance)
                if name == "music" { own.media.track = Fixtures.song }
                if name == "timer" { var timer = Countdown(name: "Tea", duration: 300); timer.start(at: own.now.addingTimeInterval(-48)); own.state.timers = [timer] }
                if name == "focus" { own.state.focus.toggle(at: own.now); own.now += 38 }
                if name == "hover" || name == "no-notch" { own.media.track = Fixtures.song }
                try await display(small, island(own, expanded: false, notched: name != "no-notch", hovering: name == "hover"), notched: name != "no-notch", floor: 330, "idle-\(name)")
            }

            // The open island.
            for tab in [IslandTab.overview, .timers, .weather, .media, .focus] {
                store.state.timers = []
                if tab == .timers {
                    store.state.timers = [("Tea", 300.0, 48.0), ("Laundry", 2700, 600)].map { name, duration, gone in
                        var timer = Countdown(name: name, duration: duration); timer.start(at: Fixtures.now.addingTimeInterval(-gone)); return timer
                    }
                }
                if tab == .focus {
                    // A session that runs, after two others today and some on the days before.
                    let sessions = [(-74.0, 50.0), (-49, 25), (-48, 25), (-26, 25), (-2, 25), (-1, 25)].map { FocusSession(endedAt: Date().addingTimeInterval($0 * 3600), duration: $1 * 60, task: "Design review") }
                    var record = try JSONSerialization.jsonObject(with: JSONEncoder().encode(store.state.focus)) as? [String: Any] ?? [:]
                    record["history"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sessions))
                    store.state.focus = try JSONDecoder().decode(type(of: store.state.focus), from: JSONSerialization.data(withJSONObject: record))
                    store.state.focus.toggle(at: Fixtures.now.addingTimeInterval(-38))
                }
                store.tab = tab; store.media.track = Fixtures.song
                let open = island(store, expanded: true)
                store.now = Fixtures.now
                // Opening starts the measurements. They end here, and fixed figures take their place.
                try await Task.sleep(for: .milliseconds(400))
                store.monitor.preview()
                try await display(CGSize(width: 680, height: 560), open, floor: 560, "island-\(tab.rawValue)")
            }
            store.state.timers = []; store.state.focus.toggle(at: Fixtures.now); store.media.track = nil; store.tab = .overview; store.expanded = false

            // The launcher.
            let model = services.model
            store.calendar.events = Fixtures.events(from: Date())
            store.state.preferences.launcher.clipboardPaused = true
            store.state.preferences.launcher.chat.service = .anthropic
            services.library.forgetAllUse()
            services.library.edit { library in
                library.snippets = Fixtures.snippets
                library.configure("dyno:clipboard") { $0.favourite = true; $0.alias = "cb" }
                library.configure("dyno:grabtext") { $0.favourite = true }
            }
            services.apps.refresh(); services.apply()
            for _ in 0..<200 where services.apps.apps.count < 20 { try await Task.sleep(for: .milliseconds(20)) }
            let launcher = AnyView(DynoThemedRoot { LauncherView(model: model) }.environmentObject(store)), talk = Conversation()
            talk.messages = Fixtures.talk
            let shots: [(String, LauncherTab, String)] = [("home", .all, ""), ("search", .all, "cal"), ("currency", .all, "120 usd in inr"), ("clipboard", .clipboard, ""), ("snippets", .snippets, ""), ("emoji", .emoji, ""), ("ask", .all, "")]
            for (name, tab, query) in shots {
                model.didHide(); model.willShow()
                if tab != .all { model.open(tab) }
                model.query = query
                if name == "ask" { services.chat.open(talk, services) }
                store.toast = nil
                try await Task.sleep(for: .milliseconds(150))
                let size = CGSize(width: LauncherController.size.width + 100, height: LauncherController.size.height + 90)
                let ground = Layer(view: AnyView(PageWallpaper(dark: dark, floor: size.height)), frame: CGRect(origin: .zero, size: size))
                try await photograph([ground, Layer(view: launcher, frame: CGRect(origin: CGPoint(x: 50, y: 42), size: LauncherController.size), shadow: true)], size, corner: 22, width: 1280, folder, "launcher-\(name)-\(appearance.rawValue)")
                guard name == "home" else { continue }
                // All of a display: the closed island and the launcher.
                let whole = CGSize(width: 1200, height: 770), edge = 14.0, closed = island(try Fixtures.store(appearance), expanded: false)
                try await photograph([
                    Layer(view: AnyView(PageWallpaper(dark: dark, floor: whole.height)), frame: CGRect(origin: .zero, size: whole)),
                    Layer(view: AnyView(PageMenuBar(dark: dark).padding(.horizontal, edge)), frame: CGRect(x: 0, y: edge, width: whole.width, height: notch.height)),
                    Layer(view: closed.0, frame: CGRect(origin: CGPoint(x: (whole.width - closed.1.width) / 2, y: edge), size: closed.1)),
                    Layer(view: launcher, frame: CGRect(origin: CGPoint(x: (whole.width - LauncherController.size.width) / 2, y: 152), size: LauncherController.size), shadow: true),
                    Layer(view: AnyView(DisplayEdge(notch: notch, edge: edge, whole: true)), frame: CGRect(origin: .zero, size: whole))
                ], whole, corner: 30, width: 2000, folder, "hero-\(appearance.rawValue)")
            }
            model.didHide()
        }
    }
    /// Shows the layers as windows, photographs them and rounds the corners of the picture.
    @MainActor private static func photograph(_ layers: [Layer], _ size: CGSize, corner: CGFloat, width: CGFloat, _ folder: URL, _ name: String) async throws {
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let screen = NSScreen.main, let symbol = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImageFromArray") else { throw CocoaError(.featureUnsupported) }
        let left = (screen.frame.midX - size.width / 2).rounded(), top = (screen.frame.midY + size.height / 2).rounded()
        let windows = layers.enumerated().map { index, layer in
            let frame = CGRect(x: left + layer.frame.minX, y: top - layer.frame.maxY, width: layer.frame.width, height: layer.frame.height)
            let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = layer.shadow
            window.level = .init(NSWindow.Level.floating.rawValue + index); window.appearance = NSApp.appearance; window.ignoresMouseEvents = true
            let hosting = NSHostingView(rootView: layer.view.ignoresSafeArea()); hosting.sizingOptions = []
            window.contentView = hosting; window.setFrame(frame, display: true); window.orderFrontRegardless()
            window.makeFirstResponder(nil)
            return window
        }
        try await Task.sleep(for: .milliseconds(500))
        var numbers = windows.reversed().map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        let image = unsafeBitCast(symbol, to: Capture.self)(CGRect(x: left, y: screen.frame.maxY - top, width: size.width, height: size.height), CFArrayCreate(nil, &numbers, numbers.count, nil), 0)?.takeRetainedValue()
        for window in windows { window.orderOut(nil); window.contentView = nil }
        let area = CGRect(x: 0, y: 0, width: width.rounded(), height: (width * size.height / size.width).rounded()), scale = width / size.width
        guard let image, let context = CGContext(data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        context.interpolationQuality = .high
        context.addPath(CGPath(roundedRect: area, cornerWidth: corner * scale, cornerHeight: corner * scale, transform: nil)); context.clip()
        context.draw(image, in: area)
        // A thin rim, so that a black display stands out on a dark page.
        context.addPath(CGPath(roundedRect: area.insetBy(dx: scale / 2, dy: scale / 2), cornerWidth: (corner - 0.5) * scale, cornerHeight: (corner - 0.5) * scale, transform: nil))
        context.setStrokeColor(CGColor(gray: 0.55, alpha: 0.45)); context.setLineWidth(scale); context.strokePath()
        guard let result = context.makeImage(), let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        let file = folder.appendingPathComponent("\(name).png")
        try png.write(to: file)
        print(file.path)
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

/// A desktop picture made for the README: a low sun over hills, in the evening or in the morning.
private struct PageWallpaper: View {
    let dark: Bool
    /// The height of the whole picture. A view that is less high shows the upper part.
    let floor: CGFloat

    var body: some View {
        Canvas { context, size in
            func color(_ hex: UInt32, _ opacity: Double = 1) -> Color { Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: opacity) }
            let width = size.width, unit = floor / 600
            let sky: [UInt32] = dark ? [0x3B1E63, 0x8A2F6F, 0xDB4C5E, 0xFF8E5E, 0xFFC78A] : [0x7FB7E6, 0xB4D3EE, 0xF6DDD6, 0xFFD0B0, 0xFFBE94]
            context.fill(Path(CGRect(x: 0, y: 0, width: width, height: floor)), with: .linearGradient(Gradient(colors: sky.map { color($0) }), startPoint: .zero, endPoint: CGPoint(x: width * 0.12, y: floor * 0.86)))
            let sun = CGPoint(x: width * 0.76, y: floor * 0.5), radius = 118 * unit
            context.fill(Path(ellipseIn: CGRect(x: sun.x - radius * 4, y: sun.y - radius * 4, width: radius * 8, height: radius * 8)), with: .radialGradient(Gradient(colors: [color(0xFFF1D0, 0.55), color(0xFFF1D0, 0)]), center: sun, startRadius: radius, endRadius: radius * 4))
            context.fill(Path(ellipseIn: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2)), with: .color(color(dark ? 0xFFE3B0 : 0xFFF6E3)))
            let ranges: [(Double, Double, Double, Double, UInt32, UInt32)] = dark
                ? [(0.64, 34, 5.2, 0.4, 0xC23F62, 0x9A2F63), (0.74, 28, 7.4, 2.2, 0x8C2A62, 0x5F1F57), (0.83, 24, 6.1, 4.0, 0x57204F, 0x35143F), (0.92, 16, 8.3, 1.1, 0x2B1138, 0x1A0B28)]
                : [(0.64, 34, 5.2, 0.4, 0xF2AFA0, 0xE69A98), (0.74, 28, 7.4, 2.2, 0xD98A92, 0xBE7590), (0.83, 24, 6.1, 4.0, 0xA5698E, 0x855A88), (0.92, 16, 8.3, 1.1, 0x6E4F80, 0x553F6E)]
            for (base, height, length, offset, upper, lower) in ranges {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: floor + 2))
                for step in 0...160 {
                    let part = Double(step) / 160, wave = sin(part * length + offset) + 0.42 * sin(part * length * 2.3 + offset * 2)
                    path.addLine(to: CGPoint(x: width * part, y: floor * base + height * unit * wave))
                }
                path.addLine(to: CGPoint(x: width, y: floor + 2)); path.closeSubpath()
                context.fill(path, with: .linearGradient(Gradient(colors: [color(upper), color(lower)]), startPoint: CGPoint(x: 0, y: floor * base - height * unit), endPoint: CGPoint(x: 0, y: floor * min(1, base + 0.2))))
            }
        }
    }
}

/// The black edge of a display with its notch, in front of everything else.
private struct DisplayEdge: View {
    let notch: CGSize, edge: CGFloat
    /// All four sides, or only the upper one.
    let whole: Bool

    var body: some View {
        ZStack(alignment: .top) {
            if whole {
                GeometryReader { area in
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: area.size))
                        path.addRoundedRect(in: CGRect(origin: .zero, size: area.size).insetBy(dx: edge, dy: edge), cornerSize: CGSize(width: 16, height: 16), style: .continuous)
                    }.fill(.black, style: FillStyle(eoFill: true))
                }
            } else {
                Color.black.frame(height: edge)
            }
            UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10, style: .continuous).fill(.black).frame(width: notch.width, height: notch.height + edge)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct PageMenuBar: View {
    let dark: Bool

    var body: some View {
        HStack(spacing: 18) {
            Text("Notes").fontWeight(.bold)
            ForEach(["File", "Edit", "Format", "View", "Window"], id: \.self) { Text($0) }
            Spacer()
            Image(systemName: "wifi"); Image(systemName: "battery.75percent")
            Text("Sat 31 Oct  \(Date.now.formatted(date: .omitted, time: .shortened))")
        }
        .font(.system(size: 13, weight: .medium)).foregroundStyle(dark ? .white : .black.opacity(0.85))
        .padding(.horizontal, 16).frame(maxHeight: .infinity)
    }
}

/// Everything shown in the pictures. None of it comes from the user's data.
@MainActor private enum Fixtures {
    static let now = CommandLine.arguments.contains("page") ? Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 10, minute: 18)) ?? Date() : Date(timeIntervalSince1970: 1793422800)
    static let snippets = [
        Snippet(name: "Email signature", text: "Best wishes,\nAsha", keyword: ";sig"), Snippet(name: "Meeting notes", text: "# {argument name=\"Topic\"}\n{date}\n\nDecisions\n- {cursor}", keyword: ";mtg"),
        Snippet(name: "Support reply", text: "Thank you for writing. I will look into it today and get back to you.", keyword: ";thx")
    ]
    static let talk = [
        ChatMessage(role: .user, text: "Why is the sky blue?"),
        ChatMessage(role: .assistant, text: "Sunlight contains all colours. Air scatters **short wavelengths** far more than long ones, so blue light reaches you from every direction.\n\n- At noon the path through the air is short, and blue dominates.\n- At sunset the path is long. Most blue is scattered away, and red is left.\n\n`scattering ∝ 1 / wavelength⁴`")
    ]
    static let links = #"[{"title":"How paper is made","address":"https://example.com/paper","note":"For the weekend","read":false},{"title":"A short history of tea","address":"https://example.org/tea","note":"","read":false},{"title":"Notes on typography","address":"https://example.net/type","note":"","read":true}]"#

    static let song = YouTubeState(title: "Low Tide", author: "The Paper Lanterns", paused: false, position: 76, duration: 214, url: "https://www.youtube.com")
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
        store.state.preferences.glass = ["glass", "page"].contains { CommandLine.arguments.contains($0) } // Offscreen pictures cannot show it.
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
