import Foundation

extension KeyedDecodingContainer {
    /// A missing field takes the fallback, so files from other versions load.
    func value<Value: Decodable>(_ key: Key, or fallback: @autoclosure () -> Value) throws -> Value {
        try decodeIfPresent(Value.self, forKey: key) ?? fallback()
    }
}

public struct Snippet: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name, text, keyword: String
    public var modified: Date
    public init(id: UUID = UUID(), name: String, text: String, keyword: String, modified: Date = Date()) {
        self.id = id; self.name = name; self.text = text; self.keyword = keyword; self.modified = modified
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id), name: try values.value(.name, or: ""), text: try values.value(.text, or: ""),
                  keyword: try values.value(.keyword, or: ""), modified: try values.value(.modified, or: .distantPast))
    }
}

public struct Quicklink: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name, link: String
    public var modified: Date
    public init(id: UUID = UUID(), name: String, link: String, modified: Date = Date()) {
        self.id = id; self.name = name; self.link = link; self.modified = modified
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id), name: try values.value(.name, or: ""), link: try values.value(.link, or: ""), modified: try values.value(.modified, or: .distantPast))
    }
}

public struct WindowLayout: Codable, Identifiable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        public var bundle, title: String
        public var display: Int
        /// Position and size as shares of the display's usable area.
        public var share: [Double]
        public init(bundle: String, title: String, display: Int, share: [Double]) { self.bundle = bundle; self.title = title; self.display = display; self.share = share }
    }
    public var id: UUID
    public var name: String
    public var windows: [Window]
    public var modified: Date
    public init(id: UUID = UUID(), name: String, windows: [Window], modified: Date = Date()) {
        self.id = id; self.name = name; self.windows = windows; self.modified = modified
    }
}

public struct AICommand: Codable, Identifiable, Equatable, Sendable {
    public enum Output: String, Codable, CaseIterable, Sendable { case show, paste, copy }
    public var id: UUID
    public var name, prompt: String
    public var output: Output
    public var modified: Date
    public init(id: UUID = UUID(), name: String, prompt: String, output: Output = .show, modified: Date = Date()) {
        self.id = id; self.name = name; self.prompt = prompt; self.output = output; self.modified = modified
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id), name: try values.value(.name, or: ""), prompt: try values.value(.prompt, or: ""),
                  output: (try? values.decode(Output.self, forKey: .output)) ?? .show, modified: try values.value(.modified, or: .distantPast))
    }
}

/// What the user changed about one command: its alias, shortcut, and where it appears.
public struct CommandSettings: Codable, Equatable, Sendable {
    public var alias = ""
    public var favourite = false
    public var fallback = false
    public var hidden = false
    public var hotkey: KeyCombination?
    public var modified = Date.distantPast
    public init() {}
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        alias = try values.value(.alias, or: "")
        favourite = try values.value(.favourite, or: false)
        fallback = try values.value(.fallback, or: false)
        hidden = try values.value(.hidden, or: false)
        hotkey = try? values.decode(KeyCombination.self, forKey: .hotkey)
        modified = try values.value(.modified, or: .distantPast)
    }
}

/// Everything the user makes in the launcher. This is what sync and export carry.
public struct Library: Codable, Equatable, Sendable {
    public var version = 1
    public var snippets: [Snippet] = []
    public var quicklinks: [Quicklink] = []
    public var layouts: [WindowLayout] = []
    public var aiCommands: [AICommand] = []
    public private(set) var commands: [String: CommandSettings] = [:]
    /// Records that were deleted and when, so another Mac does not bring them back.
    public private(set) var deleted: [String: Date] = [:]

    public init() {}
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.value(.version, or: 1)
        snippets = try values.value(.snippets, or: [])
        quicklinks = try values.value(.quicklinks, or: [])
        layouts = try values.value(.layouts, or: [])
        aiCommands = try values.value(.aiCommands, or: [])
        commands = try values.value(.commands, or: [:])
        deleted = try values.value(.deleted, or: [:])
    }

    /// A few editable examples for a new installation. Fixed identifiers keep them single when Macs sync.
    public static var starter: Library {
        func id(_ number: Int) -> UUID { UUID(uuidString: String(format: "D1200000-0000-4000-8000-%012d", number))! }
        var library = Library()
        library.quicklinks = [
            Quicklink(id: id(1), name: "Search the web", link: "https://duckduckgo.com/?q={query}", modified: .distantPast),
            Quicklink(id: id(2), name: "Search Wikipedia", link: "https://en.wikipedia.org/w/index.php?search={query}", modified: .distantPast),
            Quicklink(id: id(3), name: "Search Maps", link: "maps://?q={query}", modified: .distantPast)
        ]
        library.snippets = [Snippet(id: id(4), name: "Today’s date", text: "{date format=\"d MMMM yyyy\"}", keyword: ";date", modified: .distantPast)]
        library.aiCommands = [
            AICommand(id: id(5), name: "Fix spelling and grammar", prompt: "Correct the spelling and grammar of this text. Keep its meaning, tone and language. Reply with the corrected text only.\n\n{selection}", output: .paste, modified: .distantPast),
            AICommand(id: id(6), name: "Summarise", prompt: "Summarise this text in a few short points. Use its language.\n\n{selection}", modified: .distantPast),
            AICommand(id: id(7), name: "Explain simply", prompt: "Explain this clearly to someone new to the subject.\n\n{selection}", modified: .distantPast),
            AICommand(id: id(8), name: "Translate", prompt: "Translate this text to {argument name=\"Language\" default=\"English\"}. Reply with the translation only.\n\n{selection}", modified: .distantPast)
        ]
        for id in ["quicklink:\(id(1).uuidString)", "quicklink:\(id(2).uuidString)"] { library.commands[id] = { var settings = CommandSettings(); settings.fallback = true; return settings }() }
        return library
    }

    public func settings(for command: String) -> CommandSettings { commands[command] ?? CommandSettings() }
    public mutating func configure(_ command: String, at now: Date = Date(), _ change: (inout CommandSettings) -> Void) {
        var settings = settings(for: command)
        change(&settings)
        settings.modified = now
        commands[command] = settings
    }
    public mutating func remove(snippet id: UUID, at now: Date = Date()) { snippets.removeAll { $0.id == id }; deleted["snippet:\(id.uuidString)"] = now }
    public mutating func remove(quicklink id: UUID, at now: Date = Date()) { quicklinks.removeAll { $0.id == id }; deleted["quicklink:\(id.uuidString)"] = now }
    public mutating func remove(layout id: UUID, at now: Date = Date()) { layouts.removeAll { $0.id == id }; deleted["layout:\(id.uuidString)"] = now }
    public mutating func remove(aiCommand id: UUID, at now: Date = Date()) { aiCommands.removeAll { $0.id == id }; deleted["ai:\(id.uuidString)"] = now }

    public var recordCount: Int { snippets.count + quicklinks.count + layouts.count + aiCommands.count }

    /// Takes in an exported file. The user asks for these records, so one that was deleted here comes back.
    public mutating func add(_ file: Library, at now: Date = Date()) {
        var file = file
        func renew<Record>(_ records: inout [Record], _ kind: String, _ id: (Record) -> UUID, _ modified: WritableKeyPath<Record, Date>) {
            for index in records.indices where deleted.removeValue(forKey: "\(kind):\(id(records[index]).uuidString)") != nil { records[index][keyPath: modified] = now }
        }
        renew(&file.snippets, "snippet", { $0.id }, \.modified)
        renew(&file.quicklinks, "quicklink", { $0.id }, \.modified)
        renew(&file.layouts, "layout", { $0.id }, \.modified)
        renew(&file.aiCommands, "ai", { $0.id }, \.modified)
        file.deleted = [:]
        self = Self.merged([self, file], now: now)
    }

    /// Combines copies from several Macs. For every record the latest change wins, and the result does not depend on the order.
    public static func merged(_ libraries: [Library], now: Date = Date()) -> Library {
        var result = Library()
        result.version = libraries.map(\.version).max() ?? 1
        for library in libraries { result.deleted.merge(library.deleted) { max($0, $1) } }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func latest<Record: Codable>(_ records: [(String, Record)], _ date: (Record) -> Date) -> [String: Record] {
            var best: [String: Record] = [:]
            for (key, record) in records {
                if let gone = result.deleted[key], gone >= date(record) { continue }
                guard let current = best[key] else { best[key] = record; continue }
                let tie = date(record) == date(current)
                // Two different edits at the same moment: compare their contents, so every Mac picks the same one.
                if date(record) > date(current) || (tie && ((try? encoder.encode(record)).map(Array.init) ?? []).lexicographicallyPrecedes((try? encoder.encode(current)).map(Array.init) ?? [])) { best[key] = record }
            }
            return best
        }
        func named<Record>(_ records: [String: Record], _ name: KeyPath<Record, String>) -> [Record] {
            records.sorted { ($0.value[keyPath: name].lowercased(), $0.key) < ($1.value[keyPath: name].lowercased(), $1.key) }.map(\.value)
        }
        result.snippets = named(latest(libraries.flatMap { $0.snippets.map { ("snippet:\($0.id.uuidString)", $0) } }) { $0.modified }, \.name)
        result.quicklinks = named(latest(libraries.flatMap { $0.quicklinks.map { ("quicklink:\($0.id.uuidString)", $0) } }) { $0.modified }, \.name)
        result.layouts = named(latest(libraries.flatMap { $0.layouts.map { ("layout:\($0.id.uuidString)", $0) } }) { $0.modified }, \.name)
        result.aiCommands = named(latest(libraries.flatMap { $0.aiCommands.map { ("ai:\($0.id.uuidString)", $0) } }) { $0.modified }, \.name)
        result.commands = latest(libraries.flatMap { $0.commands.map { ($0.key, $0.value) } }) { $0.modified }
        result.deleted = result.deleted.filter { now.timeIntervalSince($0.value) < 365 * 86400 }
        return result
    }
}
