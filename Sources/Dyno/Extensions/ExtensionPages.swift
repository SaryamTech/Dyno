import AppKit
import DynoCore
import SwiftUI

/// One element that an extension has drawn.
struct ExtensionNode {
    var type: String
    var props: [String: Any]
    var children: [ExtensionNode]
    var text: String

    init?(_ json: Any) {
        guard let json = json as? [String: Any], let type = json["type"] as? String else { return nil }
        self.type = type
        text = json["text"] as? String ?? ""
        props = json["props"] as? [String: Any] ?? [:]
        children = (json["children"] as? [Any] ?? []).compactMap(ExtensionNode.init)
    }
    /// Text given directly, or as `{ value: … }`.
    func string(_ name: String) -> String { Self.string(props[name]) }
    static func string(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        if let fields = value as? [String: Any] { return fields["value"].map(string) ?? "" }
        return ""
    }
    func flag(_ name: String) -> Bool { props[name] as? Bool ?? false }
    func function(_ name: String) -> Int? { (props[name] as? [String: Any])?["$function"] as? Int }
    /// An element that was passed as a property.
    func slot(_ name: String) -> ExtensionNode? { children.first { $0.type == "slot" && $0.string("name") == name }?.children.first }
    var content: [ExtensionNode] { children.filter { $0.type != "slot" } }
}

/// A running command and the pages it shows.
@MainActor final class ExtensionSession {
    private static var running: [ObjectIdentifier: ExtensionSession] = [:]
    private let runner: ExtensionRunner
    private let package: ExtensionPackage
    private let command: ExtensionManifest.Command
    private unowned let services: LauncherServices
    private var pages: [Int: ExtensionPage] = [:]
    private var ending = false

    static func start(_ command: ExtensionManifest.Command, of package: ExtensionPackage, settings: [String: Any], arguments: [String: String], services: LauncherServices) {
        let session = ExtensionSession(command, package, services)
        running[ObjectIdentifier(session)] = session
        let dark = services.store.state.preferences.appearance == .dark || (services.store.state.preferences.appearance == .system && NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        session.runner.start(command, settings: settings, arguments: arguments, appearance: dark ? "dark" : "light")
        // A command without a page is given a minute.
        if !command.showsPage { Task { try? await Task.sleep(for: .seconds(60)); session.end() } }
    }
    private init(_ command: ExtensionManifest.Command, _ package: ExtensionPackage, _ services: LauncherServices) {
        self.command = command; self.package = package; self.services = services
        runner = ExtensionRunner(package: package)
        runner.ask = { [weak self] name, arguments, reply in self?.answer(name, arguments, reply) }
        runner.ended = { [weak self] problem in
            guard let self else { return }
            if let problem { self.failed(problem) }
            if !command.showsPage { self.end() }
        }
    }
    private func end() {
        guard !ending else { return }
        ending = true
        // Work that was started just before the page closed may still finish.
        Task { try? await Task.sleep(for: .seconds(5)); runner.stop(); Self.running[ObjectIdentifier(self)] = nil }
    }
    private func failed(_ problem: String) {
        if let page = pages.values.max(by: { $0.root < $1.root }), page.tree == nil { page.show(problem: problem) } else { services.model.report("\(package.manifest.title): \(problem)") }
    }
    func invoke(_ root: Int, _ function: Int, _ arguments: [Any] = []) { runner.invoke(root: root, function: function, arguments: arguments) }

    private func answer(_ name: String, _ arguments: [String: Any], _ reply: @escaping ExtensionRunner.Reply) {
        let root = arguments["root"] as? Int ?? 0, model = services.model
        func text(_ key: String) -> String { ExtensionNode.string(arguments[key]) }
        switch name {
        case "push":
            let page = ExtensionPage(root: root, session: self, package: package, services: services)
            pages[root] = page
            page.pageID = model.push(command.title, closed: { [weak self] in
                guard let self else { return }
                pages[root] = nil
                runner.popped(root: root)
                if pages.isEmpty { end() }
            }, view: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity))
        case "draw": if let tree = (arguments["tree"] as? [Any])?.compactMap(ExtensionNode.init).first(where: { $0.type != "#text" }) { pages[root]?.draw(tree) }
        case "pop": if let page = pages[root], model.pages.last?.id == page.pageID { model.pop() }
        case "failed": failed(text("message"))
        case "toast":
            let line = [text("title"), text("message")].filter { !$0.isEmpty }.joined(separator: ": ")
            // Progress messages only make sense while the launcher is open.
            if text("style") != "ANIMATED" || model.isVisible { model.report(line) }
            reply(.success(nil))
        case "hideToast": reply(.success(nil))
        case "hud": model.hide(); services.controller.show(notice: text("title")); reply(.success(nil))
        case "close": model.hide(); reply(.success(nil))
        case "popToRoot":
            // Its own pages go whatever was typed into them: the extension has just used that text.
            while let top = model.pages.last?.id, pages.values.contains(where: { $0.pageID == top }) { model.pop() }
            model.popAll()
            reply(.success(nil))
        case "copy": services.output.copy(text("content")); reply(.success(nil))
        case "readClipboard": reply(.success(NSPasteboard.general.string(forType: .string)))
        case "paste": model.hide(); run(reply) { try await self.services.output.paste(text("content")); return nil }
        case "selectedText": run(reply) { let text = try await self.services.output.selectedText(); if text.isEmpty { throw DynoError("No text is selected.") }; return text }
        case "frontmostApplication": reply(.success(NSWorkspace.shared.frontmostApplication.map { ["name": $0.localizedName ?? "", "path": $0.bundleURL?.path ?? "", "bundleId": $0.bundleIdentifier ?? ""] }))
        case "applications": reply(.success(services.apps.apps.map { ["name": $0.name, "path": $0.path, "bundleId": $0.bundle] }))
        case "open": run(reply) { try self.open(text("target"), with: arguments["application"] as? String); return nil }
        case "showInFinder": NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: (text("path") as NSString).expandingTildeInPath)]); reply(.success(nil))
        case "openPreferences": services.openSettings(.extensions); reply(.success(nil))
        case "confirm":
            var action = LauncherAction(text("button"), "checkmark", confirmation: .init(title: text("title"), detail: text("message"), button: text("button"), destructive: arguments["destructive"] as? Bool ?? false), after: .stay) { reply(.success(true)) }
            action.cancelled = { reply(.success(false)) }
            if !model.isVisible { services.controller.show() }
            model.perform(action)
        default: reply(.failure(DynoError("“\(name)” is not available in Dyno.")))
        }
    }
    private func run(_ reply: @escaping ExtensionRunner.Reply, _ work: @escaping @MainActor () async throws -> Any?) { Task { do { reply(.success(try await work())) } catch { reply(.failure(error)) } } }
    private func open(_ target: String, with application: String?) throws {
        guard let application, !application.isEmpty else {
            // An extension may open web and app links, but not start programs by path.
            guard let url = URL(string: target), let scheme = url.scheme, scheme != "file" else { throw DynoError("Extensions can only open links.") }
            try LauncherServices.open(target)
            return
        }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: application) ?? services.apps.apps.first(where: { $0.name == application || $0.path == application }).map({ URL(fileURLWithPath: $0.path) }), let url = URL(string: target), url.scheme != nil, url.scheme != "file" else { throw DynoError("“\(target)” cannot be opened with \(application).") }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// One page of an extension: a list or grid, a detail text, or a form.
@MainActor final class ExtensionPage: ObservableObject {
    let root: Int
    var pageID = UUID()
    @Published private(set) var tree: ExtensionNode?
    private(set) weak var session: ExtensionSession?
    let package: ExtensionPackage
    private let services: LauncherServices
    private var list: ExtensionListSource?
    private var form: FormModel?
    private var shape = ""

    init(root: Int, session: ExtensionSession, package: ExtensionPackage, services: LauncherServices) { self.root = root; self.session = session; self.package = package; self.services = services }

    func draw(_ tree: ExtensionNode) {
        self.tree = tree
        let changedShape = shape != tree.type
        shape = tree.type
        switch tree.type {
        case "List", "Grid":
            if changedShape { let source = ExtensionListSource(page: self); list = source; services.model.replace(pageID, title: title(tree), content: .list(source)) } else { list?.changed?() }
        case "Form":
            if changedShape { let model = formModel(tree); form = model; services.model.replace(pageID, title: title(tree), content: .form(model)) } else { updateForm(tree) }
        case "Detail": if changedShape { services.model.replace(pageID, title: title(tree), content: .view(AnyView(ExtensionDetailView(page: self))), actions: { [weak self] in self?.actions(self?.tree?.slot("actions")) ?? [] }) }
        default: show(problem: "This page starts with “\(tree.type)”, which Dyno cannot show.")
        }
    }
    func show(problem: String) {
        shape = "problem"
        services.model.replace(pageID, title: package.manifest.title, content: .view(AnyView(LauncherEmptyView(empty: LauncherEmpty(symbol: "exclamationmark.triangle", title: "The extension stopped", detail: problem)) {})))
    }
    private func title(_ tree: ExtensionNode) -> String { let title = tree.string("navigationTitle"); return title.isEmpty ? package.manifest.title : title }
    func call(_ function: Int?, _ arguments: [Any] = []) { if let function { session?.invoke(root, function, arguments) } }

    // MARK: Actions, icons and details

    func actions(_ panel: ExtensionNode?, prefix: String = "") -> [LauncherAction] {
        guard let panel else { return [] }
        if panel.type == "Action" { return [action(panel, prefix)] }
        return panel.content.flatMap { node -> [LauncherAction] in
            switch node.type {
            case "Action": return [action(node, prefix)]
            case "ActionPanel.Submenu": return actions(node, prefix: node.string("title") + " › ")
            default: return actions(node, prefix: prefix)
            }
        }
    }
    private func action(_ node: ExtensionNode, _ prefix: String) -> LauncherAction {
        let function = node.function("onAction"), submits = node.flag("submits")
        var symbol = "arrow.right.circle"
        if case .symbol(let name)? = icon(node.props["icon"]) { symbol = name }
        return LauncherAction(prefix + node.string("title"), symbol, shortcut: Self.shortcut(node.props["shortcut"]), after: .stay) { [weak self] in
            guard let self else { return }
            if submits { form?.send() } else { call(function) }
        }
    }
    private static let keys: [String: Int] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "l": 37, "j": 38, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "return": 36, "enter": 36, "delete": 51, "backspace": 51, "space": 49, "arrowup": 126, "arrowdown": 125, "arrowleft": 123, "arrowright": 124
    ]
    private static func shortcut(_ value: Any?) -> KeyCombination? {
        guard var fields = value as? [String: Any] else { return nil }
        if let mac = fields["macOS"] as? [String: Any] { fields = mac }
        guard let key = (fields["key"] as? String).flatMap({ keys[$0.lowercased()] }) else { return nil }
        var modifiers: KeyCombination.Modifiers = []
        for name in fields["modifiers"] as? [String] ?? [] { switch name { case "cmd": modifiers.insert(.command); case "ctrl": modifiers.insert(.control); case "opt", "alt": modifiers.insert(.option); case "shift": modifiers.insert(.shift); default: break } }
        return KeyCombination(key: key, modifiers: modifiers)
    }
    func icon(_ value: Any?) -> LauncherIcon? {
        if let fields = value as? [String: Any] {
            if let source = fields["source"] { let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua; return icon((source as? [String: Any]).flatMap { $0[dark ? "dark" : "light"] ?? $0["light"] } ?? source) }
            if let color = fields["color"] { return icon(color) }
            return icon(fields["value"])
        }
        guard let text = value as? String, !text.isEmpty else { return nil }
        if text.hasPrefix("icon:") { return .symbol(ExtensionIcons.symbol(String(text.dropFirst(5)))) }
        if text.hasPrefix("color:") { return .color(ExtensionIcons.color(String(text.dropFirst(6)))) }
        if text.hasPrefix("#") { return Color(hexText: text).map { .color($0) } }
        if text.hasPrefix("https://") { return RemoteImages.shared.image(text) { [weak self] in self?.list?.changed?() }.map { .image($0) } ?? .symbol("photo") }
        if text.unicodeScalars.count <= 8, text.unicodeScalars.first?.properties.isEmoji == true, !text.contains(".") { return .text(text) }
        if let file = package.asset(text) { return .picture(file) }
        return NSImage(systemSymbolName: text, accessibilityDescription: nil) == nil ? nil : .symbol(text)
    }
    static func facts(_ metadata: ExtensionNode?) -> [(String, String)] {
        (metadata?.content ?? []).compactMap { node in
            switch node.type {
            case "Metadata.Label": return (node.string("title"), node.string("text"))
            case "Metadata.Link": return (node.string("title"), node.string("text"))
            case "Metadata.TagList": return (node.string("title"), node.content.map { $0.string("text") }.joined(separator: ", "))
            default: return nil
            }
        }
    }

    // MARK: Forms

    private func fields(_ tree: ExtensionNode) -> [FormField] {
        var number = 0
        return tree.content.compactMap { node in
            number += 1
            let id = node.string("id").isEmpty ? "field\(number)" : node.string("id")
            let value = node.props["value"] ?? node.props["defaultValue"]
            var field = FormField(id: id, kind: .line, label: node.string("title"), value: ExtensionNode.string(value), placeholder: node.string("placeholder"), help: [node.string("info"), node.string("error")].filter { !$0.isEmpty }.joined(separator: " "))
            switch node.type {
            case "Field.line": break
            case "Field.secret": field.kind = .secret
            case "Field.text": field.kind = .text
            case "Field.toggle": field.kind = .toggle; field.placeholder = node.string("label"); field.value = value as? Bool == true ? "true" : "false"
            case "Field.choice":
                let choices = (node.content.flatMap { $0.type == "Dropdown.Section" ? $0.content : [$0] }).map { (title: $0.string("title"), value: $0.string("value")) }
                field.kind = .choice(choices)
                if field.value.isEmpty { field.value = choices.first?.value ?? "" }
            case "Field.date": field.kind = .date; field.value = ((value as? [String: Any])?["$date"] as? NSNumber)?.stringValue ?? ""
            case "Field.note": field.kind = .note; field.label = [node.string("title"), node.string("text")].filter { !$0.isEmpty }.joined(separator: ": ")
            default: return nil
            }
            return field
        }
    }
    private func submitted(_ values: [String: String], _ fields: [FormField]) -> [String: Any] {
        Dictionary(fields.compactMap { field -> (String, Any)? in
            let value = values[field.id] ?? ""
            switch field.kind {
            case .note: return nil
            case .toggle: return (field.id, value == "true")
            case .date: return (field.id, Double(value).map { ["$date": $0] as Any } ?? NSNull())
            default: return (field.id, value)
            }
        }) { first, _ in first }
    }
    private func formModel(_ tree: ExtensionNode) -> FormModel {
        let submit = actions(tree.slot("actions")).first
        let model = FormModel(fields(tree), button: submit?.title ?? "Done") { [weak self] values in
            guard let self, let tree = self.tree, let panel = tree.slot("actions"), let node = Self.submitAction(panel) else { return }
            call(node.function("onAction"), [submitted(values, fields(tree))])
        }
        model.edited = { [weak self] id, value in
            guard let self, let tree = self.tree else { return }
            var number = 0
            for node in tree.content { number += 1; if (node.string("id").isEmpty ? "field\(number)" : node.string("id")) == id, let function = node.function("onChange") { call(function, [submitted([id: value], fields(tree))[id] ?? value]) } }
        }
        return model
    }
    private static func submitAction(_ panel: ExtensionNode) -> ExtensionNode? {
        if panel.type == "Action" { return panel.flag("submits") ? panel : nil }
        return panel.content.lazy.compactMap(submitAction).first
    }
    private func updateForm(_ tree: ExtensionNode) {
        guard let form else { return }
        let fresh = fields(tree)
        form.fields = fresh
        var number = 0
        for node in tree.content {
            number += 1
            let id = node.string("id").isEmpty ? "field\(number)" : node.string("id")
            guard let field = fresh.first(where: { $0.id == id }) else { continue }
            // A field with a `value` is steered by the extension; the others keep what the user typed.
            if node.props["value"] != nil || form.values[id] == nil, form.values[id] != field.value { form.values[id] = field.value }
        }
    }
}

@MainActor final class ExtensionListSource: LauncherSource {
    private weak var page: ExtensionPage?
    var changed: (() -> Void)?
    private var lastQuery = ""
    init(page: ExtensionPage) { self.page = page }
    private var tree: ExtensionNode? { page?.tree }
    var prompt: String { let text = tree?.string("searchBarPlaceholder") ?? ""; return text.isEmpty ? "Search" : text }
    var isLoading: Bool { tree?.flag("isLoading") ?? false }
    var showsDetail: Bool { tree?.flag("isShowingDetail") ?? false }
    var columns: Int {
        guard tree?.type == "Grid" else { return 1 }
        if let columns = tree?.props["columns"] as? Int { return min(12, max(2, columns)) }
        return tree?.string("itemSize") == "small" ? 11 : tree?.string("itemSize") == "large" ? 5 : 8
    }

    func sections(for query: String) -> [LauncherSection] {
        guard let page, let tree else { return [] }
        let search = tree.function("onSearchTextChange")
        if query != lastQuery { lastQuery = query; page.call(search, [query]) }
        // An extension that listens to the text does its own searching, unless it says otherwise.
        let filters = tree.props["filtering"].map { ($0 as? Bool) ?? true } ?? (search == nil)
        let words = SearchQuery(query)
        var number = 0
        var used: Set<String> = []
        func rows(_ nodes: [ExtensionNode]) -> [LauncherItem] {
            nodes.filter { $0.type == "Item" }.compactMap { node in
                number += 1
                var item = item(node, number, page, tree)
                if !used.insert(item.id).inserted { item.id += ":\(number)" }
                guard filters, !words.isEmpty else { return item }
                let keywords = (node.props["keywords"] as? [String] ?? []) + [item.subtitle]
                return words.score(SearchEntry(title: item.title, keywords: keywords)).map { $0 > 0.3 } == true ? item : nil
            }
        }
        var sections = [LauncherSection(title: "", items: rows(tree.content))]
        for (index, node) in tree.content.filter({ $0.type == "Section" }).enumerated() { sections.append(LauncherSection(title: node.string("title").isEmpty ? String(repeating: " ", count: index + 1) : node.string("title"), items: rows(node.content))) }
        return sections
    }
    func empty(for query: String) -> LauncherEmpty {
        let node = tree?.content.first { $0.type == "EmptyView" }
        let title = node?.string("title") ?? "", detail = node?.string("description") ?? ""
        var symbol = "tray"
        if case .symbol(let name)? = page?.icon(node?.props["icon"]) { symbol = name }
        let action = page?.actions(node?.slot("actions") ?? tree?.slot("actions")).first
        return LauncherEmpty(symbol: symbol, title: isLoading ? "Loading" : title.isEmpty ? "Nothing here" : title, detail: isLoading ? "" : detail, action: isLoading ? nil : action)
    }
    private func item(_ node: ExtensionNode, _ number: Int, _ page: ExtensionPage, _ tree: ExtensionNode) -> LauncherItem {
        let id = node.string("id")
        var texts: [String] = []
        for accessory in node.props["accessories"] as? [[String: Any]] ?? [] {
            for key in ["text", "tag"] where accessory[key] != nil { texts.append(ExtensionNode.string(accessory[key])) }
            if let date = (accessory["date"] as? [String: Any]).flatMap({ ($0["$date"] ?? ($0["value"] as? [String: Any])?["$date"]) as? NSNumber }) { texts.append(Date(timeIntervalSince1970: date.doubleValue / 1000).formatted(.relative(presentation: .named))) }
        }
        texts.removeAll(where: \.isEmpty)
        let title = node.string("title")
        let detail = node.slot("detail")
        return LauncherItem(id: "row:\(id.isEmpty ? "\(number)" : id)", icon: page.icon(tree.type == "Grid" ? node.props["content"] : node.props["icon"]) ?? .symbol("circle.fill"), title: title.isEmpty ? "Item \(number)" : title, subtitle: node.string("subtitle"), kind: texts.joined(separator: "  "), detail: detail.map { detail in
            { LauncherDetail(content: detail.string("markdown").isEmpty ? .none : .markdown(detail.string("markdown")), facts: ExtensionPage.facts(detail.slot("metadata"))) }
        }) { [weak page] in
            guard let page else { return [] }
            return page.actions(node.slot("actions")) + self.filters(page)
        }
    }
    /// The drop-down next to the search field becomes a set of actions, so it stays within reach of the keyboard.
    private func filters(_ page: ExtensionPage) -> [LauncherAction] {
        guard let menu = tree?.slot("searchBarAccessory"), let change = menu.function("onChange") else { return [] }
        return menu.content.flatMap { $0.type == "Dropdown.Section" ? $0.content : [$0] }.map { option in
            LauncherAction("Show: \(option.string("title"))", "line.3.horizontal.decrease.circle", after: .stay) { page.call(change, [option.string("value")]) }
        }
    }
}

private struct ExtensionDetailView: View {
    @ObservedObject var page: ExtensionPage
    var body: some View {
        if let tree = page.tree {
            let facts = ExtensionPage.facts(tree.slot("metadata"))
            HStack(spacing: 0) {
                ScrollView {
                    if tree.flag("isLoading"), tree.string("markdown").isEmpty { ProgressView().controlSize(.small).padding(40) }
                    MarkdownText(tree.string("markdown")).font(.system(size: 13.5)).padding(22)
                }.frame(maxWidth: .infinity)
                if !facts.isEmpty {
                    Rectangle().fill(DynoPalette.hairline).frame(width: 1)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                                VStack(alignment: .leading, spacing: 2) { Text(fact.0).font(.system(size: 11.5)).foregroundStyle(DynoPalette.secondary); Text(fact.1).textSelection(.enabled) }.accessibilityElement(children: .combine)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                    }.frame(width: 220)
                }
            }
        }
    }
}

/// Small pictures from the web, for the rows of extensions.
@MainActor final class RemoteImages {
    static let shared = RemoteImages()
    private let cache = NSCache<NSString, NSImage>()
    private var asked: Set<String> = []
    private let session = URLSession(configuration: .ephemeral)
    private init() { cache.countLimit = 300 }
    func image(_ address: String, arrived: @escaping () -> Void) -> NSImage? {
        if let image = cache.object(forKey: address as NSString) { return image }
        guard asked.count < 1000, asked.insert(address).inserted, let url = URL(string: address) else { return nil }
        Task {
            guard let (data, _) = try? await session.data(from: url), data.count < 5_000_000, let image = NSImage(data: data) else { return }
            cache.setObject(image, forKey: address as NSString)
            arrived()
        }
        return nil
    }
}

/// Icon and colour names that extensions use, matched to symbols of macOS.
enum ExtensionIcons {
    private static let symbols: [String: String] = [
        "AddPerson": "person.badge.plus", "Airplane": "airplane", "AppWindow": "macwindow", "ArrowClockwise": "arrow.clockwise", "ArrowDown": "arrow.down", "ArrowLeft": "arrow.left", "ArrowRight": "arrow.right", "ArrowUp": "arrow.up", "ArrowNe": "arrow.up.right", "AtSymbol": "at", "Battery": "battery.100percent", "Bell": "bell", "BlankDocument": "doc", "Bolt": "bolt", "Book": "book", "Bookmark": "bookmark", "Box": "shippingbox", "Brush": "paintbrush", "Bubble": "bubble.left", "Bug": "ladybug", "Building": "building.2",
        "Calculator": "plus.forwardslash.minus", "Calendar": "calendar", "Camera": "camera", "Car": "car", "Cart": "cart", "Check": "checkmark", "CheckCircle": "checkmark.circle", "Checkmark": "checkmark", "ChevronDown": "chevron.down", "ChevronRight": "chevron.right", "Circle": "circle", "CircleFilled": "circle.fill", "Clipboard": "doc.on.clipboard", "Clock": "clock", "Cloud": "cloud", "CodeBlock": "chevron.left.forwardslash.chevron.right", "Cog": "gearshape", "Coin": "centsign.circle", "CommandSymbol": "command", "ComputerChip": "cpu", "CopyClipboard": "doc.on.doc", "CreditCard": "creditcard",
        "Desktop": "desktopcomputer", "Document": "doc.text", "Dot": "circle.fill", "Download": "arrow.down.circle", "Droplets": "drop", "Duplicate": "plus.square.on.square", "Envelope": "envelope", "Exclamationmark": "exclamationmark", "ExclamationMark": "exclamationmark", "Eye": "eye", "EyeDisabled": "eye.slash", "Filter": "line.3.horizontal.decrease", "Finder": "folder", "Flag": "flag", "Folder": "folder", "Gauge": "gauge.medium", "Gear": "gearshape", "Gift": "gift", "Globe": "globe", "Goal": "target", "Hammer": "hammer", "Hashtag": "number", "Heart": "heart", "Highlight": "highlighter", "Hourglass": "hourglass", "House": "house",
        "Image": "photo", "Info": "info.circle", "Key": "key", "Keyboard": "keyboard", "Leaf": "leaf", "LightBulb": "lightbulb", "Link": "link", "List": "list.bullet", "Lock": "lock", "LockUnlocked": "lock.open", "MagnifyingGlass": "magnifyingglass", "Map": "map", "Message": "message", "Microphone": "mic", "Minus": "minus", "Mobile": "iphone", "Monitor": "display", "Moon": "moon", "Mountain": "mountain.2", "Mug": "mug", "MusicNote": "music.note", "Network": "network", "NewDocument": "doc.badge.plus", "NewFolder": "folder.badge.plus", "Paperclip": "paperclip", "Pause": "pause", "Pencil": "pencil", "Person": "person", "PersonCircle": "person.circle", "Phone": "phone", "Pin": "pin", "PinDisabled": "pin.slash", "Play": "play", "Plug": "powerplug", "Plus": "plus", "PlusCircle": "plus.circle", "Power": "power", "Print": "printer",
        "QuestionMark": "questionmark", "QuestionMarkCircle": "questionmark.circle", "Quicklink": "link", "QuoteBlock": "text.quote", "Receipt": "receipt", "Redo": "arrow.uturn.forward", "Repeat": "repeat", "Rocket": "paperplane", "RotateClockwise": "arrow.clockwise", "SaveDocument": "square.and.arrow.down", "Shield": "shield", "Shuffle": "shuffle", "Sidebar": "sidebar.left", "Snippets": "text.quote", "SpeakerOn": "speaker.wave.2", "SpeakerOff": "speaker.slash", "Star": "star", "StarFilled": "star.fill", "Stars": "sparkles", "Stop": "stop", "Stopwatch": "stopwatch", "Store": "storefront", "Sun": "sun.max", "Switch": "switch.2", "Tag": "tag", "Terminal": "terminal", "Text": "text.alignleft", "ThumbsUp": "hand.thumbsup", "ThumbsDown": "hand.thumbsdown", "Ticket": "ticket", "Trash": "trash", "Trophy": "trophy", "TwoPeople": "person.2", "Undo": "arrow.uturn.backward", "Upload": "arrow.up.circle", "Video": "video", "Wallet": "wallet.pass", "Wand": "wand.and.stars", "Warning": "exclamationmark.triangle", "Weights": "dumbbell", "Wifi": "wifi", "Window": "macwindow", "Wrench": "wrench", "XMarkCircle": "xmark.circle", "Xmark": "xmark", "XMark": "xmark"
    ]
    static func symbol(_ name: String) -> String { symbols[name] ?? "circle.grid.2x2" }
    static func color(_ name: String) -> Color {
        switch name {
        case "Blue": return .blue; case "Green": return .green; case "Magenta": return .pink; case "Orange": return .orange; case "Purple": return .purple; case "Red": return .red; case "Yellow": return .yellow
        case "SecondaryText": return DynoPalette.secondary
        default: return .primary
        }
    }
}

struct ExtensionSettings: View {
    let services: LauncherServices
    @Binding var preferences: LauncherPreferences
    @EnvironmentObject private var store: DynoStore
    var body: some View {
        SettingSwitch("Allow extensions", isOn: $preferences.extensionsEnabled)
        note("Extensions add commands written by other people. They are off until you allow them, and each one asks for your trust before it runs. Dyno runs built extensions in a common launcher format through its own compatibility layer. Only part of that format is supported: extensions that read files, run programs or sign in with OAuth do not work.")
        if preferences.extensionsEnabled {
            Rectangle().fill(DynoPalette.hairline).frame(height: 1)
            SettingRow("Add from a folder", titleIsRead: true) { Button("Choose…") { add() } }
            ForEach(preferences.extensions) { grant in row(grant) }
            if !preferences.extensions.isEmpty { Button("Check for changes") { services.extensions.recheck(); store.objectWillChange.send() } }
        }
    }
    @ViewBuilder private func row(_ grant: ExtensionGrant) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                switch services.extensions.status[grant.folder] {
                case .ready(let package):
                    Text(package.manifest.title).fontWeight(.medium)
                    Text("\(package.manifest.commands.count) \(package.manifest.commands.count == 1 ? "command" : "commands")").foregroundStyle(DynoPalette.secondary)
                    Spacer()
                    if !(package.manifest.settings + package.manifest.commands.flatMap(\.settings)).isEmpty { Button("Settings…") { services.extensions.editSettings(package, grant) } }
                case .changed(let package):
                    Text(package.manifest.title).fontWeight(.medium)
                    Text("Changed, not running").foregroundStyle(DynoPalette.secondary)
                    Spacer()
                    Button("Review…") { services.extensions.askForTrust(package, update: true) }
                case .broken(let reason): Text((grant.folder as NSString).lastPathComponent).fontWeight(.medium); Text(reason).foregroundStyle(DynoPalette.secondary).lineLimit(2); Spacer()
                case nil: Text((grant.folder as NSString).lastPathComponent); Spacer(); ProgressView().controlSize(.small)
                }
                Button("Remove") { services.extensions.remove(grant) }
            }
            Text((grant.folder as NSString).abbreviatingWithTildeInPath).font(.system(size: 11)).foregroundStyle(DynoPalette.secondary).lineLimit(1).truncationMode(.middle)
        }.padding(12).dynoSurface(radius: 10)
    }
    private func note(_ text: String) -> some View { Text(text).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
    private func add() {
        Task {
            guard let folder = await services.chooseFolder("Choose the folder of a built extension. It contains package.json and one .js file per command.") else { return }
            do {
                let package = try await Task.detached { try ExtensionPackage.read(URL(fileURLWithPath: folder)) }.value
                if preferences.extensions.contains(where: { $0.folder != package.folder.path && (($0.folder as NSString).lastPathComponent == package.manifest.name) }) { services.model.report("An extension with this name is already added."); return }
                services.extensions.askForTrust(package, update: false)
            } catch { services.model.report(error.localizedDescription) }
        }
    }
}
