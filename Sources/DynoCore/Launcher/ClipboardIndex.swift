import Foundation

/// The clipboard history made ready for searching. Folding a text costs far more than looking through it, so each one is folded once.
public struct ClipboardIndex: Sendable {
    /// How much of each text is searched. The rest is kept, but not found.
    public static let searchedCharacters = 20_000

    private struct Prepared: Sendable {
        let text: [UInt8]
        /// What the row shows: its title, the app it came from and its kind.
        let label: SearchText
    }
    private var prepared: [UUID: Prepared] = [:]
    public var count: Int { prepared.count }
    public init() {}

    private static func folded(_ text: some StringProtocol) -> [UInt8] { Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf8) }

    /// Reads entries it does not know and forgets those that are gone. False when it was stopped.
    @discardableResult public mutating func prepare(_ entries: [ClipboardEntry], stop: () -> Bool = { false }) -> Bool {
        for entry in entries where prepared[entry.id] == nil {
            if stop() { return false }
            prepared[entry.id] = Prepared(text: Self.folded(entry.text.prefix(Self.searchedCharacters)), label: SearchText("\(entry.label) \(entry.source?.name ?? "") \(entry.kind.rawValue)"))
        }
        if prepared.count > entries.count {
            let known = Set(entries.map(\.id))
            prepared = prepared.filter { known.contains($0.key) }
        }
        return true
    }
    /// The entries that contain the text, or that come from an app or are of a kind with that name. Nil when it was stopped.
    public mutating func matches(_ query: String, in entries: [ClipboardEntry], stop: () -> Bool = { false }) -> [UUID]? {
        guard prepare(entries, stop: stop) else { return nil }
        let wanted = Self.folded(query.trimmingCharacters(in: .whitespacesAndNewlines)), words = SearchQuery(query)
        guard !wanted.isEmpty else { return entries.map(\.id) }
        var found: [UUID] = []
        for entry in entries {
            if stop() { return nil }
            guard let text = prepared[entry.id] else { continue }
            if Self.contains(text.text, wanted) || words.score(text.label).map({ $0 > 0.4 }) == true { found.append(entry.id) }
        }
        return found
    }
    private static func contains(_ text: [UInt8], _ wanted: [UInt8]) -> Bool {
        !text.isEmpty && text.withUnsafeBytes { text in wanted.withUnsafeBytes { memmem(text.baseAddress!, text.count, $0.baseAddress!, $0.count) != nil } }
    }
}
