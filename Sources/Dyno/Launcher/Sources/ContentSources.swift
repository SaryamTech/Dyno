import AppKit
import DynoCore
import SwiftUI

@MainActor final class FilesSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Search files or filter (e.g. pdfs in downloads last week)" }
    var showsDetail: Bool { true }
    var isLoading: Bool { services.files.isSearching }
    func activate() {
        services.files.changed = { [weak self] in self?.changed?() }
        services.files.prepare()
        // Request one-time Downloads/Documents/Desktop folder access so macOS Spotlight includes them instead of silently stripping them.
        if services.files.needsFolderAccessCheck {
            Task { [weak self] in
                guard let self else { return }
                await self.services.controller.whileHeldOpen(activate: false) {
                    _ = await self.services.files.ensureFolderAccess()
                }
            }
        }
    }
    func deactivate() { services.files.changed = {}; services.files.cancel() }

    func sections(for query: String) -> [LauncherSection] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        services.files.search(trimmed)
        let parsed = SmartFileQuery.parse(trimmed)
        let title: String
        if parsed.hasFilters {
            var parts: [String] = []
            if let kind = parsed.kind { parts.append(kind.label) }
            if let folder = parsed.folder { parts.append("in \(folder.label)") }
            if parsed.modifiedSince != nil { parts.append("recent") }
            if let min = parsed.minBytes { parts.append("> \(ByteText.storage(UInt64(min)))") }
            if let max = parsed.maxBytes { parts.append("< \(ByteText.storage(UInt64(max)))") }
            title = parts.isEmpty ? "Filtered files" : parts.joined(separator: " · ")
        } else {
            title = trimmed.count < FileSearch.enough ? "Opened before – type three letters or a filter like “pdfs last week”" : "Files"
        }
        var sections: [LauncherSection] = []
        if !services.files.blockedFolders.isEmpty {
            let list = services.files.blockedFolders.joined(separator: ", ")
            let notice = LauncherItem(
                id: "files:permissions",
                icon: .symbol("folder.badge.questionmark"),
                title: "Include \(list) in file search",
                subtitle: "macOS hides these folders until allowed in Privacy & Security → Files & Folders",
                kind: "Permission"
            ) { [services] in
                [
                    LauncherAction("Open Files & Folders settings", "hand.raised") {
                        try LauncherServices.open("x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")
                    },
                    LauncherAction("Check access again", "arrow.clockwise", after: .reload) {
                        await services.controller.whileHeldOpen {
                            _ = await services.files.ensureFolderAccess(force: true)
                        }
                    }
                ]
            }
            sections.append(LauncherSection(title: "Folder access", items: [notice]))
        }
        sections.append(LauncherSection(title: title, items: services.files.paths.map { FilesSource.item($0, services) }))
        return sections
    }
    func empty(for query: String) -> LauncherEmpty {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let parsed = SmartFileQuery.parse(trimmed)
        if trimmed.isEmpty { return LauncherEmpty(symbol: "doc.text.magnifyingglass", title: "Find a file", detail: "Type a name or a plain-English filter like “pdfs last week over 5mb”, “screenshots today”, or “images under 2mb”.") }
        if !parsed.hasFilters && trimmed.count < FileSearch.enough { return LauncherEmpty(symbol: "doc.text.magnifyingglass", title: "Go on typing", detail: "None of the files you opened before has this in its name. With three letters Dyno asks Spotlight for all files in your home folder.") }
        return LauncherEmpty(symbol: "doc.questionmark", title: isLoading ? "Searching" : "No file found", detail: isLoading ? "Asking Spotlight." : "Spotlight found no matching files for “\(trimmed)” in your home folder.")
    }
    static func item(_ path: String, _ services: LauncherServices) -> LauncherItem {
        let url = URL(fileURLWithPath: path)
        return LauncherItem(id: "file:\(path)", icon: .file(path), title: url.lastPathComponent, subtitle: (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath, detail: {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey, .isDirectoryKey])
            var facts = [("Kind", values?.localizedTypeDescription ?? "File")]
            if values?.isDirectory != true, let size = values?.fileSize { facts.append(("Size", ByteText.storage(UInt64(size)))) }
            if let date = values?.contentModificationDate { facts.append(("Changed", date.formatted(date: .abbreviated, time: .shortened))) }
            facts.append(("Where", (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath))
            return LauncherDetail(content: .file(url), facts: facts)
        }) {
            var actions: [LauncherAction] = [
                LauncherAction("Open", "arrow.up.forward.app") { guard NSWorkspace.shared.open(url) else { throw DynoError("macOS could not open this file.") } },
                LauncherAction("Show in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) },
                LauncherAction("Copy file", "doc.on.doc", shortcut: .command(Key.c, .shift)) { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([url as NSURL]) },
                LauncherAction("Copy path", "link", shortcut: .command(Key.c, .option)) { services.output.copy(path) },
                LauncherAction("Put on the island’s shelf", "tray", shortcut: .command(Key.s)) { services.store.importFiles([url]); services.controller.show(notice: "\(url.lastPathComponent) is on the shelf.") }
            ]
            if LocalFileTools.isImage(url) {
                actions.append(LauncherAction("Compress image onto shelf", "arrow.down.right.and.arrow.up.left") {
                    services.store.runShelfTool({ _ in "Compressed \(url.lastPathComponent) onto the shelf." }) { dir in
                        let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-compressed.jpg")
                        return [try LocalFileTools.compressImage(at: url, destination: out)]
                    }
                    services.controller.show(notice: "Compressing \(url.lastPathComponent) onto the shelf…")
                })
                actions.append(LauncherAction("Copy text from image (OCR)", "text.viewfinder") {
                    let text = try await Task.detached(priority: .userInitiated) { try LocalFileTools.recognizeText(at: url) }.value
                    guard !text.isEmpty else { throw DynoError("No text found in \(url.lastPathComponent).") }
                    services.output.copy(text)
                    services.controller.show(notice: "Copied \(text.count) characters of text.")
                })
            } else if LocalFileTools.isPDF(url) {
                actions.append(LauncherAction("Compress PDF onto shelf", "doc.zipper") {
                    services.store.runShelfTool({ _ in "Compressed \(url.lastPathComponent) onto the shelf." }) { dir in
                        let out = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-compressed.pdf")
                        return [try LocalFileTools.compressPDF(at: url, destination: out)]
                    }
                    services.controller.show(notice: "Compressing \(url.lastPathComponent) onto the shelf…")
                })
            }
            actions.append(LauncherAction("Move to Trash…", "trash", confirmation: .init(title: "Move “\(url.lastPathComponent)” to the Trash?", detail: "You can put it back from the Trash.", button: "Move to Trash"), after: .reload) { try await Workspace.recycle([url]); services.files.forget(path) })
            return actions
        }
    }
}

@MainActor final class ClipboardSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Search what you copied" }
    var showsDetail: Bool { true }

    /// Looks through the history on another thread. It is an actor, so one question is answered at a time.
    private actor Finder {
        private var index = ClipboardIndex()
        func prepare(_ entries: [ClipboardEntry]) { index.prepare(entries) { Task.isCancelled } }
        func matches(_ query: String, in entries: [ClipboardEntry]) -> [UUID]? { index.matches(query, in: entries) { Task.isCancelled } }
    }
    private struct Question: Equatable { var text: String; var revision: Int }
    private var finder = Finder()
    private var question: Question?
    private var answer: (question: Question, found: Set<UUID>)?
    private var searching: Task<Void, Never>?
    var awaitsResults: Bool { question != nil && answer?.question != question }
    private struct Row { var pinned: Bool, at: Date, day: Date, item: LauncherItem }
    /// Rows made for this visit. Making them again for every letter would cost more than finding them.
    private var rows: [UUID: Row] = [:]

    func activate() {
        guard services.preferences.clipboardEnabled else { return }
        services.clipboard.prune()
        searching = Task { [finder, entries = services.clipboard.timeline.entries] in await finder.prepare(entries) }
    }
    func deactivate() {
        searching?.cancel()
        finder = Finder()
        question = nil
        answer = nil
        rows = [:]
    }

    func sections(for query: String) -> [LauncherSection] {
        guard services.preferences.clipboardEnabled else { question = nil; return [] }
        let entries = services.clipboard.timeline.entries, text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { searching?.cancel(); question = nil; return grouped(entries) }
        let new = Question(text: text, revision: services.clipboard.revision)
        if let answer, answer.question == new { question = new; return grouped(entries.filter { answer.found.contains($0.id) }) }
        if question != new { search(new, entries) }
        return []
    }
    private func search(_ new: Question, _ entries: [ClipboardEntry]) {
        question = new
        searching?.cancel()
        searching = Task(priority: .userInitiated) { [weak self, finder] in
            guard let found = await finder.matches(new.text, in: entries), let self, question == new else { return }
            answer = (new, Set(found))
            changed?()
        }
    }
    private func grouped(_ entries: [ClipboardEntry]) -> [LauncherSection] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date()), yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var groups: [[LauncherItem]] = [[], [], [], []]
        for entry in entries { groups[entry.pinned ? 0 : entry.copiedAt >= today ? 1 : entry.copiedAt >= yesterday ? 2 : 3].append(row(entry, today, yesterday)) }
        return zip(["Pinned", "Today", "Yesterday", "Earlier"], groups).map { LauncherSection(title: $0, items: $1) }
    }
    private func row(_ entry: ClipboardEntry, _ today: Date, _ yesterday: Date) -> LauncherItem {
        if let row = rows[entry.id], row.pinned == entry.pinned, row.at == entry.copiedAt, row.day == today { return row.item }
        var item = item(entry)
        let recent = entry.copiedAt >= (entry.pinned ? today : yesterday)
        item.kind = recent ? entry.copiedAt.formatted(date: .omitted, time: .shortened) : entry.copiedAt.formatted(.dateTime.day().month(.abbreviated))
        rows[entry.id] = Row(pinned: entry.pinned, at: entry.copiedAt, day: today, item: item)
        return item
    }
    func empty(for query: String) -> LauncherEmpty {
        let preferences = services.preferences
        if !preferences.clipboardEnabled {
            return LauncherEmpty(symbol: "doc.on.clipboard", title: "Keep what you copy", detail: "Dyno can remember text, links, pictures and files you copy, on this Mac only. Passwords and items marked private are skipped. You can pause, exclude apps or clear everything at any time.", action: LauncherAction("Turn on clipboard history", "doc.on.clipboard", after: .reload) { [services] in services.preferences.clipboardEnabled = true })
        }
        if services.clipboard.isBlockedByMacOS { return LauncherEmpty(symbol: "hand.raised", title: "macOS keeps the clipboard from Dyno", detail: "Allow Dyno under Privacy & Security → Paste from Other Apps.") }
        if preferences.clipboardPaused { return LauncherEmpty(symbol: "pause.circle", title: "Clipboard history is paused", detail: "Nothing you copy is recorded.", action: LauncherAction("Resume", "play", after: .reload) { [services] in services.preferences.clipboardPaused = false }) }
        return LauncherEmpty(symbol: "doc.on.clipboard", title: query.isEmpty ? "Nothing copied yet" : "Nothing found", detail: query.isEmpty ? "Copy something, and it appears here." : "Nothing you copied matches “\(query)”.")
    }

    static func icon(_ entry: ClipboardEntry, _ history: ClipboardHistory) -> LauncherIcon {
        switch entry.kind {
        case .text: return .symbol("text.alignleft")
        case .link: return .symbol("link")
        case .color: return Color(hexText: entry.text).map { .color($0) } ?? .symbol("paintpalette")
        case .image: return history.pictureFile(entry).map { .picture($0) } ?? .symbol("photo")
        case .files: return entry.text.split(separator: "\n").first.map { .file(String($0)) } ?? .symbol("doc")
        }
    }
    private func item(_ entry: ClipboardEntry) -> LauncherItem {
        let history = services.clipboard
        return LauncherItem(id: "clip:\(entry.id.uuidString)", icon: Self.icon(entry, history), title: entry.label, detail: {
            let content: LauncherDetail.Content
            switch entry.kind {
            case .image: content = history.pictureFile(entry).map { .picture($0) } ?? .none
            case .files: content = entry.text.split(separator: "\n").first.map { .file(URL(fileURLWithPath: String($0))) } ?? .none
            default: content = .text(String(entry.text.prefix(20000)))
            }
            var facts = [("Copied", entry.copiedAt.formatted(date: .abbreviated, time: .shortened))]
            if let source = entry.source { facts.append(("From", source.name)) }
            facts.append(entry.kind == .image || entry.kind == .files ? ("Size", ByteText.storage(UInt64(entry.bytes))) : ("Characters", "\((entry.text as NSString).length)"))
            return LauncherDetail(content: content, facts: facts)
        }) { [services] in
            var actions = [
                LauncherAction("Paste", "doc.on.clipboard") {
                    if entry.kind == .image || entry.kind == .files { try history.copy(entry); try await services.output.pasteClipboard() } else { try await services.output.paste(entry.text) }
                },
                LauncherAction("Copy", "doc.on.doc") { try history.copy(entry) }
            ]
            if entry.kind == .link { actions.append(LauncherAction("Open link", "safari", shortcut: .command(31)) { try LauncherServices.open(entry.text) }) }
            if entry.kind != .image && entry.kind != .files { actions.append(LauncherAction("Save as snippet…", "text.badge.plus", shortcut: .command(Key.s), after: .stay) { services.edit(nil, text: entry.text) }) }
            return actions + [
                LauncherAction(entry.pinned ? "Unpin" : "Pin", entry.pinned ? "pin.slash" : "pin", shortcut: .command(Key.p, .shift), after: .reload) { history.togglePin(entry.id) },
                LauncherAction("Delete", "trash", shortcut: .init(key: Key.delete, modifiers: .control), after: .reload) { history.remove(entry.id) },
                LauncherAction("Pause recording", "pause.circle", after: .reload) { services.preferences.clipboardPaused = true },
                LauncherAction("Clear everything…", "trash.slash", confirmation: .init(title: "Clear clipboard history?", detail: "All items, pinned ones too, are deleted from this Mac for good.", button: "Clear"), after: .reload) { history.clear() }
            ]
        }
    }
}

extension Color {
    /// “#f80”, “#ff8800” or “#ff8800cc”.
    init?(hexText: String) {
        var digits = hexText.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst()
        if digits.count == 3 { digits = Substring(digits.map { "\($0)\($0)" }.joined()) }
        guard digits.count == 6 || digits.count == 8, let value = UInt64(digits.count == 6 ? digits + "ff" : digits, radix: 16) else { return nil }
        self.init(.sRGB, red: Double(value >> 24 & 255) / 255, green: Double(value >> 16 & 255) / 255, blue: Double(value >> 8 & 255) / 255, opacity: Double(value & 255) / 255)
    }
}

@MainActor final class SnippetsSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Search snippets" }
    var showsDetail: Bool { true }
    func sections(for query: String) -> [LauncherSection] {
        let search = SearchQuery(query)
        let snippets = services.library.library.snippets.filter { search.isEmpty || $0.text.localizedCaseInsensitiveContains(query) || search.score(SearchEntry(title: $0.name, keywords: [$0.keyword])) != nil }
        let items = snippets.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map { services.entry(for: $0).item }.withoutKind
        let add = LauncherItem(id: "snippet.new", icon: .symbol("plus"), title: query.isEmpty ? "New snippet" : "New snippet “\(query)”") { [services] in [LauncherAction("Create", "plus", after: .stay) { services.edit(nil, text: query) }] }
        return [LauncherSection(title: "Snippets", items: items), LauncherSection(title: "Create", items: [add])]
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "text.quote", title: "No snippets", detail: "") }
}

@MainActor final class SymbolsSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Search emoji and symbols" }
    var columns: Int { 11 }
    /// Every symbol as a tile, made once.
    private lazy var items = SymbolCatalog.all.map(item)
    private lazy var positions = Dictionary(items.enumerated().map { ($1.id, $0) }) { first, _ in first }
    private lazy var groups: [LauncherSection] = {
        var order: [String] = [], members: [String: [LauncherItem]] = [:]
        for (symbol, item) in zip(SymbolCatalog.all, items) { if members[symbol.group] == nil { order.append(symbol.group) }; members[symbol.group, default: []].append(item) }
        return order.map { LauncherSection(title: $0, items: members[$0] ?? []) }
    }()
    /// Reads the character names in the background and makes the tiles, so that the first opening does not have to.
    func prepare() {
        Task {
            await Task.detached(priority: .utility) { Self.warm(SymbolCatalog.all.prefix(99).map(\.text)) }.value
            _ = groups
            _ = positions
        }
    }
    /// Draws the first screenful once, so that the emoji pictures are already in the font system's memory.
    nonisolated private static func warm(_ texts: [String]) {
        guard let context = CGContext(data: nil, width: 72, height: 72, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: 2, y: 2)
        for text in texts { CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 28.8)])), context) }
    }
    func sections(for query: String) -> [LauncherSection] {
        let search = SearchQuery(query)
        guard !search.isEmpty else {
            let recent = services.library.frequent().lazy.compactMap { self.positions[$0] }.prefix(columns).map { self.items[$0] }
            // The same emoji may not appear twice under one identifier, so the used ones get their own.
            return [LauncherSection(title: "Often used", items: recent.map { var copy = $0; copy.id = "used:" + $0.id; return copy })] + groups
        }
        let boosts = services.library.boosts(for: query)
        var matches: [(index: Int, score: Double)] = []
        matches.reserveCapacity(64)
        let all = SymbolCatalog.all
        for index in all.indices {
            guard let base = search.score(all[index].search) else { continue }
            let score = base + boosts[items[index].id]
            if score > 0.4 { matches.append((index, score)) }
        }
        // Equal scores keep the order of the catalogue.
        return [LauncherSection(title: "Results", items: matches.sorted { ($0.score, $1.index) > ($1.score, $0.index) }.prefix(110).map { items[$0.index] })]
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "face.dashed", title: "Nothing found", detail: "No emoji or symbol matches “\(query)”.") }
    private func item(_ symbol: SymbolEntry) -> LauncherItem {
        LauncherItem(id: "symbol:\(symbol.text)", icon: .text(symbol.text), title: symbol.name) { [services] in
            [
                LauncherAction("Paste \(symbol.name.lowercased())", "doc.on.clipboard") { try await services.output.paste(symbol.text) },
                LauncherAction("Copy", "doc.on.doc") { services.output.copy(symbol.text) },
                LauncherAction("Copy code point", "number", shortcut: .command(Key.c, .shift)) { services.output.copy(symbol.text.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")) }
            ]
        }
    }
}

@MainActor final class WindowsSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    private var open: [OpenWindow] = []
    private var reading: Task<Void, Never>?
    private let redraw = Throttle(.milliseconds(60))
    private(set) var isLoading = false
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Switch to a window, or arrange the one in front" }
    func activate() { load() }
    private func load() {
        guard Accessibility.isAllowed else { return }
        isLoading = true
        reading?.cancel()
        reading = Task { [weak self, services] in
            let all = await services.windows.openWindows { soFar in self?.redraw { self?.open = soFar; self?.changed?() } }
            guard !Task.isCancelled, let self else { return }
            redraw.flush()
            open = all
            isLoading = false
            changed?()
        }
    }
    func sections(for query: String) -> [LauncherSection] {
        let search = SearchQuery(query)
        func matching(_ items: [LauncherItem], _ words: (LauncherItem) -> [String] = { _ in [] }) -> [LauncherItem] {
            search.isEmpty ? items : items.compactMap { item in search.score(SearchEntry(title: item.title, keywords: words(item))).map { (item, $0) } }.filter { $0.1 > 0.3 }.sorted { $0.1 > $1.1 }.map(\.0)
        }
        var windows = matching(open.map(item)) { [$0.subtitle] }
        if !Accessibility.isAllowed {
            windows = [LauncherItem(id: "windows.allow", icon: .symbol("hand.raised"), title: "Allow Dyno to see and move windows", subtitle: "Privacy & Security → Accessibility") { [LauncherAction("Ask macOS", "hand.raised", after: .stay) { Accessibility.request() }] }]
        }
        return [
            LauncherSection(title: "Open windows", items: windows),
            LauncherSection(title: "Layouts", items: matching(services.library.library.layouts.map { services.entry(for: $0).item }).withoutKind),
            LauncherSection(title: "Arrange the window in front", items: matching(services.entries().filter { $0.item.id.hasPrefix("window:") }.map(\.item)).withoutKind)
        ]
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "macwindow", title: "Nothing found", detail: "No window or arrangement matches “\(query)”.") }
    private func item(_ window: OpenWindow) -> LauncherItem {
        let name = window.app.localizedName ?? "App"
        return LauncherItem(id: window.id, icon: window.app.bundleURL.map { .file($0.path) } ?? .symbol("macwindow"), title: window.title.isEmpty ? name : window.title, subtitle: window.title.isEmpty ? "" : name) { [services, weak self] in
            [
                LauncherAction("Switch to window", "macwindow") { services.windows.focus(window) },
                LauncherAction("Close window", "xmark", after: .reload) { try services.windows.close(window); try await Task.sleep(for: .milliseconds(150)); self?.load() }
            ]
        }
    }
}

@MainActor final class MenuSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    private var commands: [MenuCommand] = []
    private(set) var isLoading = false
    private let app = NSWorkspace.shared.frontmostApplication
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Search the menus of \(app?.localizedName ?? "the app in front")" }
    func activate() {
        guard Accessibility.isAllowed, let pid = app?.processIdentifier else { return }
        isLoading = true
        Task { commands = await Task.detached(priority: .userInitiated) { MenuReader.commands(of: pid) }.value; isLoading = false; changed?() }
    }
    func sections(for query: String) -> [LauncherSection] {
        let search = SearchQuery(query)
        let found = search.isEmpty ? commands : commands.compactMap { command in search.score(command.search).map { (command, $0) } }.filter { $0.1 > 0.3 }.sorted { $0.1 > $1.1 }.map(\.0)
        return [LauncherSection(title: app?.localizedName ?? "", items: found.prefix(200).map { command in
            LauncherItem(id: command.id, icon: app?.bundleURL.map { .file($0.path) } ?? .symbol("filemenu.and.selection"), title: command.title, subtitle: command.path, marks: command.shortcut.isEmpty ? [] : [command.shortcut]) {
                [LauncherAction("Choose", "filemenu.and.selection") {
                    try await Task.sleep(for: .milliseconds(80))
                    guard AXUIElementPerformAction(command.element, kAXPressAction as CFString) == .success else { throw DynoError("The app did not accept this menu item.") }
                }]
            }
        })]
    }
    func empty(for query: String) -> LauncherEmpty {
        if !Accessibility.isAllowed { return LauncherEmpty(symbol: "hand.raised", title: "Allow Dyno to read menus", detail: "macOS lists this under Privacy & Security → Accessibility. Dyno reads the menu bar of the app in front only while this page is open.", action: LauncherAction("Ask macOS", "hand.raised", after: .stay) { Accessibility.request() }) }
        return LauncherEmpty(symbol: "filemenu.and.selection", title: isLoading ? "Reading the menus" : "Nothing found", detail: isLoading ? "" : query.isEmpty ? "This app has no menu items available right now." : "No menu item matches “\(query)”.")
    }
}

@MainActor final class CalendarSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    private var events: [UpcomingEvent] = []
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Search the next two weeks" }
    func activate() { events = services.store.calendar.upcoming(days: 14) }
    func sections(for query: String) -> [LauncherSection] {
        let search = SearchQuery(query)
        let events = events.filter { $0.end > Date() }
        let found = search.isEmpty ? events : events.filter { search.score(SearchEntry(title: $0.title, keywords: [$0.calendar])).map { $0 > 0.3 } ?? false }
        let calendar = Calendar.current
        var days: [(Date, [UpcomingEvent])] = []
        for event in found {
            let day = max(calendar.startOfDay(for: event.start), calendar.startOfDay(for: Date()))
            if days.last?.0 == day { days[days.count - 1].1.append(event) } else { days.append((day, [event])) }
        }
        return days.map { day, events in
            let name = calendar.isDateInToday(day) ? "Today" : calendar.isDateInTomorrow(day) ? "Tomorrow" : day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return LauncherSection(title: name, items: events.map { Self.item($0, services: services) })
        }
    }
    static func item(_ event: UpcomingEvent, services: LauncherServices) -> LauncherItem {
        let time = "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
        let soon = event.start.timeIntervalSinceNow < 3600
        return LauncherItem(id: "event:\(event.id)", icon: .symbol(event.meetingURL == nil ? "calendar" : "video"), title: event.title, subtitle: soon ? event.timing(at: Date()) : time, kind: event.calendar) {
            var actions = [LauncherAction("Open Calendar", "calendar") { try LauncherServices.open("/System/Applications/Calendar.app") }, LauncherAction("Copy details", "doc.on.doc", shortcut: .command(Key.c, .shift)) { services.output.copy("\(event.title), \(event.start.formatted(date: .abbreviated, time: .shortened))") }]
            if let url = event.meetingURL {
                actions.insert(LauncherAction("Join \(MeetingLink.name(of: url))", "video") { NSWorkspace.shared.open(url) }, at: 0)
                actions.append(LauncherAction("Copy meeting link", "link") { services.output.copy(url.absoluteString) })
            }
            return actions
        }
    }
    func empty(for query: String) -> LauncherEmpty {
        if !services.store.calendar.eventsAllowed {
            return LauncherEmpty(symbol: "calendar", title: "See your meetings here", detail: "Dyno reads your calendars on this Mac to list events and their video-call links. Nothing leaves this Mac.", action: LauncherAction("Connect Calendar", "calendar", after: .reload) { [weak self] in
                guard let self else { return }
                await services.controller.whileHeldOpen { await self.services.store.calendar.requestEvents() }
                guard services.store.calendar.eventsAllowed else { throw DynoError("Allow Dyno under Privacy & Security → Calendars.") }
                activate()
            })
        }
        return LauncherEmpty(symbol: "calendar.badge.checkmark", title: query.isEmpty ? "Nothing planned" : "Nothing found", detail: query.isEmpty ? "Your calendars have no timed events in the next two weeks." : "No event matches “\(query)”.")
    }
}

@MainActor final class NotesSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Search notes and tasks" }
    func sections(for query: String) -> [LauncherSection] {
        let store = services.store
        func matches(_ text: String) -> Bool { query.isEmpty || text.localizedCaseInsensitiveContains(query.trimmingCharacters(in: .whitespaces)) }
        let tasks = store.state.checklist.filter { matches($0.title) }.map { task in
            LauncherItem(id: "task:\(task.id.uuidString)", icon: .symbol(task.done ? "checkmark.circle.fill" : "circle"), title: task.title, subtitle: task.dueAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "", kind: task.done ? "Done" : "") { [services] in
                [
                    LauncherAction(task.done ? "Mark as open" : "Mark as done", "checkmark.circle", after: .reload) { if let index = store.state.checklist.firstIndex(where: { $0.id == task.id }) { store.state.checklist[index].done.toggle(); store.changed() } },
                    LauncherAction("Copy", "doc.on.doc") { services.output.copy(task.title) },
                    LauncherAction("Delete", "trash", after: .reload) { store.state.checklist.removeAll { $0.id == task.id }; store.changed() }
                ]
            }
        }
        let lines = store.state.notes.components(separatedBy: "\n").enumerated().filter { !$0.element.allSatisfy(\.isWhitespace) && matches($0.element) }.map { index, line in
            LauncherItem(id: "note:\(index)", icon: .symbol("note.text"), title: line.trimmingCharacters(in: .whitespaces), kind: "Line \(index + 1)") { [services] in
                [LauncherAction("Open notes on the island", "note.text") { services.openIsland(.notes) }, LauncherAction("Copy line", "doc.on.doc") { services.output.copy(line) }, LauncherAction("Paste line", "doc.on.clipboard") { try await services.output.paste(line) }]
            }
        }
        var add: [LauncherItem] = []
        let text = query.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { add = [LauncherItem(id: "task.add", icon: .symbol("plus"), title: "Add “\(text)” as a task") { [services] in [LauncherAction("Add", "plus", after: .stay) { store.addTask(text); services.model.query = "" }] }] }
        return [LauncherSection(title: "Tasks", items: tasks), LauncherSection(title: "Notes", items: lines), LauncherSection(title: "Create", items: add)]
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "note.text", title: "No notes yet", detail: "Type something to add it as a task, or write on the island’s Notes page.", action: LauncherAction("Open notes on the island", "note.text") { [services] in services.openIsland(.notes) }) }
}
