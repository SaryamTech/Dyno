import AppKit
import Combine
import DynoCore
import SwiftUI

/// A row that can be found from anywhere: an app, a command, or something the user made.
struct CatalogEntry {
    var item: LauncherItem
    var search: SearchEntry
    var isApp = false
    /// Can take the typed text as its input.
    var takesText: (@MainActor (String) -> LauncherAction)?
}

private struct LauncherKey: EnvironmentKey { static let defaultValue: LauncherServices? = nil }
extension EnvironmentValues {
    /// Lets the island open the launcher and show its clipboard.
    var launcher: LauncherServices? {
        get { self[LauncherKey.self] }
        set { self[LauncherKey.self] = newValue }
    }
}

/// Everything the launcher works with. The app delegate creates one and keeps it.
@MainActor final class LauncherServices {
    let store: DynoStore
    let model = LauncherModel()
    let library: LibraryStore
    let apps: AppCatalog
    let output = TextOutput()
    let clipboard: ClipboardHistory
    let currency = CurrencyService()
    let files = FileSearch()
    let windows = WindowManager()
    let hotkeys = HotkeyCenter()
    /// Nothing in tests and on a macOS that does not allow it.
    let spotlight: SpotlightQuiet?
    /// The keys that open the launcher now.
    private(set) var activeShortcut: KeyCombination?
    let expander: SnippetExpander
    let scripts: ScriptLibrary
    let chat: ChatService
    let sync: SyncService
    let extensions: ExtensionLibrary
    private(set) var controller: LauncherController!
    private var catalog: [String: CatalogEntry] = [:]
    private var order: [CatalogEntry] = []
    private var cachedVisibleAll: [CatalogEntry] = []
    private var cachedVisibleApps: [CatalogEntry] = []
    private var cachedVisibleByID: [String: LauncherItem] = [:]
    private var cachedFallbacks: [CatalogEntry] = []
    private(set) var catalogVersion = 0
    private var stale = true
    private var subscriptions: Set<AnyCancellable> = []
    private lazy var symbols = SymbolsSource(services: self)
    /// Open apps by their path. Asking macOS takes milliseconds, so the list follows what it announces.
    private var running: [String: NSRunningApplication] = [:]
    /// Opens a section of the island.
    var openIsland: (IslandTab) -> Void = { _ in }

    var preferences: LauncherPreferences {
        get { store.state.preferences.launcher }
        set {
            guard newValue != store.state.preferences.launcher else { return }
            store.state.preferences.launcher = newValue
            store.changed()
            apply()
        }
    }

    init(store: DynoStore, appFolders: [String] = AppCatalog.standardFolders, spotlight: SpotlightQuiet? = nil) {
        self.store = store
        self.spotlight = spotlight
        apps = AppCatalog(folders: appFolders)
        library = LibraryStore()
        let output = output
        clipboard = ClipboardHistory { output.ownChange }
        expander = SnippetExpander(output: output, library: library)
        scripts = ScriptLibrary()
        chat = ChatService()
        sync = SyncService()
        extensions = ExtensionLibrary()
        controller = LauncherController(store: store, model: model)
        model.configure([
            .all: RootSource(services: self), .apps: RootSource(services: self, appsOnly: true), .files: FilesSource(services: self), .clipboard: ClipboardSource(services: self),
            .snippets: SnippetsSource(services: self), .emoji: symbols, .windows: WindowsSource(services: self), .ask: AskSource(services: self)
        ])
        model.openSettings = { [weak self] in self?.openSettings() }
        model.record = { [weak self] item, query in if item.isCommand || item.id.hasPrefix("symbol:") { self?.library.recordUse(item.id, query: query) } }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.readRunningApps(); self?.catalogChanged() }.store(in: &subscriptions)
        }
        readRunningApps()
        apps.changed = { [weak self] in self?.catalogChanged() }
        scripts.changed = { [weak self] in self?.catalogChanged() }
        extensions.changed = { [weak self] in self?.catalogChanged() }
        extensions.services = self
        library.$library.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.libraryChanged() }.store(in: &subscriptions)
        library.edited = { [weak self] in self?.syncSoon() }
    }

    /// Starts what the settings ask for. Called once at launch and after every settings change.
    func apply() {
        let preferences = preferences
        let active = !store.needsOnboarding
        clipboard.apply(active ? preferences : LauncherPreferences())
        expander.update(enabled: active && preferences.expandSnippets)
        scripts.load(folder: active ? preferences.scriptsFolder : nil)
        extensions.load(active && preferences.extensionsEnabled ? preferences.extensions : [])
        registerShortcuts()
        catalogChanged()
    }
    func start() {
        apps.refresh()
        apply()
        prepare()
        syncNow()
        if let problem = library.problem { store.showToast(problem) }
    }
    /// Gets slow first steps out of the way before anyone waits for them.
    func prepare() { symbols.prepare() }
    func stop() { spotlight?.stop(); library.saveNow(); clipboard.saveNow() }

    private func libraryChanged() { catalogChanged(); registerShortcuts(); expander.update(enabled: !store.needsOnboarding && preferences.expandSnippets) }
    private func registerShortcuts() {
        hotkeys.remove("launcher")
        hotkeys.removeAll(prefix: "command:")
        guard !store.needsOnboarding else { activeShortcut = nil; spotlight?.apply(nil); return }
        activeShortcut = nil
        if preferences.shortcutEnabled {
            let wanted = preferences.shortcut, other = LauncherPreferences.otherShortcut
            func register(_ shortcut: KeyCombination) -> Bool {
                hotkeys.set("launcher", owner: "the launcher", to: shortcut) { [weak self] in self?.toggle(); self?.spotlight?.check() }
            }
            // Without a way to quiet Spotlight, Command-Space would open both.
            let shared = wanted == LauncherPreferences.defaultShortcut && spotlight == nil && launcherConflict(wanted) != nil
            if !shared, register(wanted) { activeShortcut = wanted }
            else if wanted == LauncherPreferences.defaultShortcut, register(other) { activeShortcut = other; store.showToast("macOS did not give Dyno \(wanted.text). The launcher opens with \(other.text).") }
            else { store.showToast("The launcher shortcut \(wanted.text) could not be registered. Choose another one in Settings.") }
        }
        spotlight?.apply(preferences.quietSpotlight ? activeShortcut : nil)
        for (id, settings) in library.library.commands {
            guard let hotkey = settings.hotkey else { continue }
            hotkeys.set("command:\(id)", owner: title(of: id) ?? "another command", to: hotkey) { [weak self] in self?.run(command: id) }
        }
    }
    func toggle() { controller.toggle(); apps.refresh() }
    /// Spotlight's own shortcuts are fine for the launcher, because Dyno can keep Spotlight from answering.
    func launcherConflict(_ combination: KeyCombination) -> ShortcutConflict? {
        hotkeys.conflict(combination, for: "launcher", ignoringSystem: spotlight?.isSpotlight(combination) == true)
    }

    // MARK: Catalogue

    func catalogChanged() {
        stale = true
        catalogVersion += 1
        if model.source is RootSource, controller.isVisible { model.reload(keepSelection: true) }
    }
    private func rebuildIfNeeded() {
        guard stale else { return }
        stale = false
        order = appEntries() + CommandList.entries(self) + userEntries() + scripts.entries(self) + extensions.entries(self)
        catalog = Dictionary(order.map { ($0.item.id, $0) }) { first, _ in first }
        let lib = library.library
        cachedVisibleAll = order.filter { !lib.settings(for: $0.item.id).hidden }
        cachedVisibleApps = cachedVisibleAll.filter(\.isApp)
        cachedVisibleByID = Dictionary(cachedVisibleAll.map { ($0.item.id, $0.item) }) { first, _ in first }
        cachedFallbacks = cachedVisibleAll.filter { lib.settings(for: $0.item.id).fallback && $0.takesText != nil }
    }
    func entries() -> [CatalogEntry] { rebuildIfNeeded(); return order }
    func visibleEntries(appsOnly: Bool) -> [CatalogEntry] { rebuildIfNeeded(); return appsOnly ? cachedVisibleApps : cachedVisibleAll }
    func visibleByID() -> [String: LauncherItem] { rebuildIfNeeded(); return cachedVisibleByID }
    func visibleFallbacks() -> [CatalogEntry] { rebuildIfNeeded(); return cachedFallbacks }
    func entry(_ id: String) -> CatalogEntry? { rebuildIfNeeded(); return catalog[id] }
    func title(of id: String) -> String? { entry(id)?.item.title }

    /// Runs a command from its own shortcut. The launcher only appears when the command has something to show or ask.
    func run(command id: String) {
        guard let entry = entry(id), let action = entry.item.actions().first else { return }
        library.recordUse(id, query: "")
        if action.after == .close, action.confirmation == nil {
            Task { do { try await action.run() } catch is CancellationError {} catch { controller.show(notice: error.localizedDescription) } }
        } else {
            controller.show(fresh: true)
            model.perform(action, for: entry.item)
        }
    }

    func command(_ id: String, _ title: String, _ icon: LauncherIcon, kind: String = "Command", subtitle: String = "", keywords: [String] = [], takesText: (@MainActor (String) -> LauncherAction)? = nil, detail: (@MainActor () -> LauncherDetail)? = nil, actions: @escaping @MainActor () -> [LauncherAction]) -> CatalogEntry {
        let settings = library.library.settings(for: id)
        var marks: [String] = []
        if !settings.alias.isEmpty { marks.append(settings.alias) }
        if let hotkey = settings.hotkey { marks.append(hotkey.text) }
        let item = LauncherItem(id: id, icon: icon, title: title, subtitle: subtitle, kind: kind, marks: marks, isCommand: true, detail: detail) { [weak self] in
            actions() + (self?.settingsActions(id, title, canBeFallback: takesText != nil) ?? [])
        }
        return CatalogEntry(item: item, search: SearchEntry(title: title, keywords: keywords, alias: settings.alias), takesText: takesText)
    }
    /// The actions every command has: favourite, alias, shortcut, hiding.
    private func settingsActions(_ id: String, _ title: String, canBeFallback: Bool) -> [LauncherAction] {
        let settings = library.library.settings(for: id)
        var actions = [
            LauncherAction(settings.favourite ? "Remove from favourites" : "Add to favourites", settings.favourite ? "star.slash" : "star", shortcut: .command(Key.f, .shift), after: .reload) { [library] in library.edit { $0.configure(id) { $0.favourite.toggle() } } },
            LauncherAction("Set alias and shortcut…", "keyboard", shortcut: .command(Key.k, .shift), after: .stay) { [weak self] in self?.editSettings(of: id, title) }
        ]
        if canBeFallback {
            actions.append(LauncherAction(settings.fallback ? "Stop offering for any text" : "Offer for any text", "text.magnifyingglass", after: .reload) { [library] in library.edit { $0.configure(id) { $0.fallback.toggle() } } })
        }
        actions.append(LauncherAction("Forget how often I use this", "clock.arrow.circlepath", after: .reload) { [library] in library.forgetUse(id) })
        actions.append(LauncherAction("Hide from search", "eye.slash", after: .reload) { [library] in library.edit { $0.configure(id) { $0.hidden = true; $0.favourite = false } } })
        return actions
    }
    private func editSettings(of id: String, _ title: String) {
        let settings = library.library.settings(for: id)
        model.push(title, form: FormModel([
            FormField(id: "alias", kind: .line, label: "Alias", value: settings.alias, placeholder: "For example “gh”", help: "Typing the alias puts this first."),
            FormField(id: "shortcut", kind: .shortcut, label: "Shortcut", value: settings.hotkey?.stored ?? "", help: "Works in every app. macOS does not tell Dyno which shortcuts other apps use.")
        ], button: "Save", conflict: { [hotkeys = self.hotkeys] combination in hotkeys.conflict(combination, for: "command:\(id)")?.explanation }) { [weak self] values in
            self?.library.edit { $0.configure(id) { $0.alias = (values["alias"] ?? "").trimmingCharacters(in: .whitespaces); $0.hotkey = KeyCombination(stored: values["shortcut"] ?? "") } }
            self?.model.pop()
        })
    }

    private func readRunningApps() {
        running = Dictionary(NSWorkspace.shared.runningApplications.compactMap { app in app.bundleURL.map { ($0.path, app) } }) { first, _ in first }
    }
    private func appEntries() -> [CatalogEntry] {
        return apps.apps.map { app in
            let settings = library.library.settings(for: "app:\(app.path)")
            var entry = command("app:\(app.path)", app.name, .file(app.path), kind: "App", subtitle: running[app.path] != nil ? "Open" : "") { [weak self] in self?.appActions(app) ?? [] }
            if settings.alias.isEmpty { entry.search = app.search }
            entry.isApp = true
            return entry
        }
    }
    private func appActions(_ app: InstalledApp) -> [LauncherAction] {
        let url = URL(fileURLWithPath: app.path)
        var actions = [
            LauncherAction("Open", "arrow.up.forward.app") { try await Workspace.openApp(url) },
            LauncherAction("Show in Finder", "folder", shortcut: .command(Key.returnKey, .shift)) { NSWorkspace.shared.activateFileViewerSelecting([url]) },
            LauncherAction("Copy path", "doc.on.doc", shortcut: .command(Key.c, .shift)) { [output] in output.copy(app.path) }
        ]
        if let running = running[app.path] {
            actions.append(LauncherAction("Quit", "xmark.circle", shortcut: .command(Key.q)) { running.terminate() })
            actions.append(LauncherAction("Force quit…", "exclamationmark.octagon", confirmation: .init(title: "Force \(app.name) to quit?", detail: "Unsaved changes in \(app.name) will be lost.", button: "Force quit")) { running.forceTerminate() })
        }
        if !Leftovers.isProtected(path: app.path, bundle: app.bundle, own: Bundle.main.bundleIdentifier) {
            actions.append(LauncherAction("Uninstall…", "trash", after: .stay) { [weak self] in self.map { $0.model.push("Uninstall \(app.name)", UninstallSource(app: app, services: $0)) } })
        }
        return actions
    }

    private func userEntries() -> [CatalogEntry] {
        let library = library.library
        var entries = library.quicklinks.map { entry(for: $0) }
        entries += store.state.launchers.map { launcher in
            command("island:\(launcher.id.uuidString)", launcher.title, .symbol("arrow.up.right.square"), kind: "Shortcut") { [LauncherAction("Open", "arrow.up.right.square") { try Self.open(launcher.url) }] }
        }
        entries += library.snippets.map { entry(for: $0) }
        entries += library.aiCommands.map { chat.entry(for: $0, self) }
        entries += library.layouts.map { entry(for: $0) }
        return entries
    }

    // MARK: Quicklinks, snippets, layouts

    /// Opens a web address, an app link, or a file path.
    static func open(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = trimmed.hasPrefix("/") || trimmed.hasPrefix("~") ? URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath) : URL(string: trimmed)
        guard let url, url.scheme != nil else { throw DynoError("“\(trimmed)” is not an address Dyno can open.") }
        guard NSWorkspace.shared.open(url) else { throw DynoError("macOS found nothing that opens “\(trimmed)”.") }
    }
    /// Asks for missing values first, then closes the launcher and goes on.
    func ask(_ title: String, _ arguments: [PlaceholderText.Argument], button: String, _ run: @escaping @MainActor ([String: String]) async throws -> Void) {
        let fields = arguments.map { FormField(id: $0.name, kind: .line, label: $0.name, value: $0.fallback ?? "") }
        model.push(title, form: FormModel(fields, button: button) { [weak self] values in
            self?.model.hide()
            Task { do { try await run(values) } catch is CancellationError {} catch { self?.controller.show(notice: error.localizedDescription) } }
        })
    }
    func fill(_ text: String, _ arguments: [String: String], forLink: Bool = false) async throws -> (text: String, charactersAfterCursor: Int?) {
        try await PlaceholderFiller(output: output).fill(text, arguments: arguments, forLink: forLink)
    }

    private func entry(for link: Quicklink) -> CatalogEntry {
        let arguments = PlaceholderText(link.link).arguments
        let icon: LauncherIcon = link.link.hasPrefix("/") || link.link.hasPrefix("~") ? .file((link.link as NSString).expandingTildeInPath) : .symbol("link")
        let openWith: @MainActor ([String: String]) async throws -> Void = { [weak self] values in
            guard let self else { return }
            try Self.open(try await fill(link.link, values, forLink: true).text)
        }
        var withText: (@MainActor (String) -> LauncherAction)?
        if arguments.count == 1 { withText = { text in LauncherAction("Open", "link") { try await openWith([arguments[0].name: text]) } } }
        return command("quicklink:\(link.id.uuidString)", link.name, icon, kind: "Quicklink", takesText: withText) { [weak self] in
            [
                LauncherAction("Open", "link", after: arguments.isEmpty ? .close : .stay) { if arguments.isEmpty { try await openWith([:]) } else { self?.ask(link.name, arguments, button: "Open", openWith) } },
                LauncherAction("Copy link", "doc.on.doc", shortcut: .command(Key.c, .shift)) { self?.output.copy(link.link) },
                LauncherAction("Edit…", "pencil", shortcut: .command(Key.e), after: .stay) { self?.edit(link) },
                LauncherAction("Delete…", "trash", confirmation: .init(title: "Delete “\(link.name)”?", detail: "The quicklink is removed from this Mac and from your sync folder.", button: "Delete"), after: .reload) { self?.library.edit { $0.remove(quicklink: link.id) } }
            ]
        }
    }
    func edit(_ existing: Quicklink?) {
        model.push(existing == nil ? "New quicklink" : "Edit quicklink", form: FormModel([
            FormField(id: "name", kind: .line, label: "Name", value: existing?.name ?? "", placeholder: "Search the shop"),
            FormField(id: "link", kind: .line, label: "Link", value: existing?.link ?? "", placeholder: "https://example.com/search?q={query}", help: "A web address, an app link or a file path. {query} asks for text, {clipboard} and {selection} fill themselves in.")
        ], button: "Save") { [weak self] values in
            let name = (values["name"] ?? "").trimmingCharacters(in: .whitespaces), link = (values["link"] ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !link.isEmpty else { throw DynoError("A quicklink needs a name and a link.") }
            let record = Quicklink(id: existing?.id ?? UUID(), name: name, link: link)
            self?.library.edit { $0.quicklinks.removeAll { $0.id == record.id }; $0.quicklinks.append(record) }
            self?.model.pop()
        })
    }

    func entry(for snippet: Snippet) -> CatalogEntry {
        let arguments = PlaceholderText(snippet.text).arguments
        let paste: @MainActor ([String: String]) async throws -> Void = { [weak self] values in
            guard let self else { return }
            let filled = try await fill(snippet.text, values)
            try await output.paste(filled.text, cursorBack: filled.charactersAfterCursor ?? 0)
        }
        var entry = command("snippet:\(snippet.id.uuidString)", snippet.name, .symbol("text.quote"), kind: "Snippet", subtitle: snippet.keyword, keywords: [snippet.keyword], detail: {
            LauncherDetail(content: .text(snippet.text), facts: [("Keyword", snippet.keyword.isEmpty ? "None" : snippet.keyword), ("Characters", "\(snippet.text.count)")])
        }) { [weak self] in
            [
                LauncherAction("Paste", "doc.on.clipboard", after: arguments.isEmpty ? .close : .stay) { if arguments.isEmpty { try await paste([:]) } else { self?.ask(snippet.name, arguments, button: "Paste", paste) } },
                LauncherAction("Copy", "doc.on.doc", shortcut: .command(Key.c, .shift)) { if let self { self.output.copy(try await self.fill(snippet.text, [:]).text) } },
                LauncherAction("Edit…", "pencil", shortcut: .command(Key.e), after: .stay) { self?.edit(snippet) },
                LauncherAction("Delete…", "trash", confirmation: .init(title: "Delete “\(snippet.name)”?", detail: "The snippet is removed from this Mac and from your sync folder.", button: "Delete"), after: .reload) { self?.library.edit { $0.remove(snippet: snippet.id) } }
            ]
        }
        entry.item.marks.removeAll { $0 == snippet.keyword }
        return entry
    }
    func edit(_ existing: Snippet?, text: String = "") {
        model.push(existing == nil ? "New snippet" : "Edit snippet", form: FormModel([
            FormField(id: "name", kind: .line, label: "Name", value: existing?.name ?? "", placeholder: "Email signature"),
            FormField(id: "text", kind: .text, label: "Text", value: existing?.text ?? text, help: "Placeholders: " + PlaceholderText.reference.prefix(6).map(\.0).joined(separator: " ") + " {cursor} {argument name=\"Name\"}"),
            FormField(id: "keyword", kind: .line, label: "Keyword", value: existing?.keyword ?? "", placeholder: ";sig", help: self.preferences.expandSnippets ? "Typing it in any app inserts the text." : "Typing it in any app inserts the text, once expansion is on in Launcher settings.")
        ], button: "Save") { [weak self] values in
            guard let self else { return }
            let name = (values["name"] ?? "").trimmingCharacters(in: .whitespaces), body = values["text"] ?? "", keyword = (values["keyword"] ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !body.isEmpty else { throw DynoError("A snippet needs a name and some text.") }
            guard !keyword.contains(where: \.isWhitespace), keyword.isEmpty || keyword.count > 1 else { throw DynoError("Use a keyword of two or more characters, without spaces.") }
            if !keyword.isEmpty, let other = library.library.snippets.first(where: { $0.keyword == keyword && $0.id != existing?.id }) { throw DynoError("“\(other.name)” already uses this keyword.") }
            let record = Snippet(id: existing?.id ?? UUID(), name: name, text: body, keyword: keyword)
            library.edit { $0.snippets.removeAll { $0.id == record.id }; $0.snippets.append(record) }
            model.pop()
        })
    }

    func entry(for layout: WindowLayout) -> CatalogEntry {
        command("layout:\(layout.id.uuidString)", layout.name, .symbol("rectangle.3.group"), kind: "Layout", subtitle: "\(layout.windows.count) windows", keywords: ["window layout"]) { [weak self] in
            [
                LauncherAction("Restore windows", "rectangle.3.group") { try await self?.restore(layout) },
                LauncherAction("Replace with the current windows", "arrow.triangle.2.circlepath", confirmation: .init(title: "Replace “\(layout.name)”?", detail: "The saved positions are replaced with the windows open now.", button: "Replace"), after: .reload) {
                    guard let self else { return }
                    var fresh = try await self.windows.capture(name: layout.name)
                    fresh.id = layout.id
                    self.library.edit { [fresh] in $0.layouts.removeAll { $0.id == fresh.id }; $0.layouts.append(fresh) }
                },
                LauncherAction("Delete…", "trash", confirmation: .init(title: "Delete “\(layout.name)”?", detail: "Your windows stay where they are.", button: "Delete"), after: .reload) { self?.library.edit { $0.remove(layout: layout.id) } }
            ]
        }
    }
    private func restore(_ layout: WindowLayout) async throws {
        let missing = try await windows.apply(layout)
        if missing > 0 { throw DynoError("\(missing) of \(layout.windows.count) windows could not be placed.") }
    }
    func saveLayout() {
        model.push("Save window layout", form: FormModel([
            FormField(id: "note", kind: .note, label: "Saves the position and size of every open window. Restoring opens missing apps and puts their windows back."),
            FormField(id: "name", kind: .line, label: "Name", placeholder: "Writing")
        ], button: "Save") { [weak self] values in
            guard let self else { return }
            let name = (values["name"] ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw DynoError("Give the layout a name.") }
            try Accessibility.require(for: "save a window layout")
            model.pop()
            Task {
                do {
                    let layout = try await self.windows.capture(name: name)
                    self.library.edit { $0.layouts.append(layout) }
                    self.model.report("Saved \(layout.windows.count) windows.")
                } catch { self.model.report(error.localizedDescription) }
            }
        })
    }

    func openSettings(_ section: LauncherSettingsView.Section = .general) {
        if !controller.isVisible { controller.show(fresh: true) }
        model.popAll()
        model.push("Launcher settings", view: LauncherSettingsView(services: self, section: section).environmentObject(library).environmentObject(clipboard))
    }

    // MARK: Sync

    private var syncTask: Task<Void, Never>?
    private func syncSoon() {
        guard preferences.syncFolder != nil else { return }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.syncNow() }
        }
    }
    func syncNow() {
        guard let folder = preferences.syncFolder, !store.needsOnboarding else { return }
        Task { if let merged = await sync.run(library.library, folder: URL(fileURLWithPath: folder), identity: preferences.syncIdentity) { library.replace(with: merged) } }
    }
}
