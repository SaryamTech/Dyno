import Foundation

/// Text prepared once so that matching on every keystroke is cheap: folded letters and where words begin.
public struct SearchText: Sendable {
    let letters: [UInt16]
    let wordStart: [Bool]
    /// One bit for each letter that occurs, so that most texts can be turned away with one comparison.
    let present: UInt64

    static func bits(_ letters: some Sequence<UInt16>) -> UInt64 { letters.reduce(0) { $0 | 1 << UInt64($1 & 63) } }

    public init(_ text: String) {
        var letters: [UInt16] = []
        var starts: [Bool] = []
        var present: UInt64 = 0
        var previousWasSeparator = true
        var previousWasLower = false
        let utf8 = text.utf8
        if utf8.allSatisfy({ $0 < 128 }) {
            letters.reserveCapacity(utf8.count)
            starts.reserveCapacity(utf8.count)
            for byte in utf8 {
                let isUpper = byte >= 65 && byte <= 90
                let isLower = byte >= 97 && byte <= 122
                let isDigit = byte >= 48 && byte <= 57
                let separator = !(isUpper || isLower || isDigit)
                let unit = UInt16(isUpper ? byte + 32 : byte)
                letters.append(unit)
                starts.append(!separator && (previousWasSeparator || (isUpper && previousWasLower)))
                present |= 1 << UInt64(unit & 63)
                previousWasSeparator = separator
                previousWasLower = isLower
            }
        } else {
            for character in text.folding(options: .diacriticInsensitive, locale: nil) {
                let separator = !(character.isLetter || character.isNumber)
                let upper = character.isUppercase
                for (index, unit) in character.lowercased().utf16.enumerated() {
                    letters.append(unit)
                    starts.append(index == 0 && !separator && (previousWasSeparator || (upper && previousWasLower)))
                    present |= 1 << UInt64(unit & 63)
                }
                previousWasSeparator = separator
                previousWasLower = character.isLowercase
            }
        }
        self.letters = letters
        wordStart = starts
        self.present = present
    }
}

/// Something that can be found by its title, by extra keywords, or by the user's own alias.
public struct SearchEntry: Sendable {
    let title: SearchText
    let keywords: [SearchText]
    let alias: [UInt16]
    public init(title: String, keywords: [String] = [], alias: String = "") {
        self.title = SearchText(title)
        self.keywords = keywords.map(SearchText.init)
        self.alias = SearchText(alias).letters
    }
}

public struct SearchQuery: Sendable {
    private let words: [[UInt16]]
    private let needed: UInt64
    private let whole: [UInt16]
    public var isEmpty: Bool { words.isEmpty }

    public init(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        whole = Array(SearchText(trimmed).letters.prefix(64))
        words = trimmed.split(whereSeparator: \.isWhitespace).prefix(8).map { Array(SearchText(String($0)).letters.prefix(64)) }
        needed = SearchText.bits(words.joined())
    }

    /// 1 is the whole text, 0 is no use at all, nil is no match.
    public func score(_ text: SearchText) -> Double? {
        guard needed & ~text.present == 0, !words.isEmpty, !text.letters.isEmpty else { return nil }
        if text.letters == whole { return 1 }
        if words.count > 1, let together = Self.score(whole, in: text) { return together }
        var sum = 0.0
        for word in words {
            guard let score = Self.score(word, in: text) else { return nil }
            sum += score
        }
        return sum / Double(words.count) * (words.count > 1 ? 0.95 : 1)
    }

    public func score(_ entry: SearchEntry) -> Double? {
        if !entry.alias.isEmpty {
            if entry.alias == whole { return 1.5 }
            if entry.alias.starts(with: whole) { return 0.97 }
        }
        var best = score(entry.title)
        for keyword in entry.keywords {
            // A whole keyword is nearly as good as the title; part of one says less.
            if let score = score(keyword).map({ $0 == 1 ? 0.95 : $0 * 0.8 }), score > best ?? 0 { best = score }
        }
        return best
    }

    private static func score(_ word: [UInt16], in text: SearchText) -> Double? {
        let letters = text.letters
        guard !word.isEmpty, word.count <= letters.count else { return nil }
        let coverage = Double(word.count) / Double(letters.count)
        // Whole runs of letters come first: at the beginning, at the start of a word, then anywhere.
        var inside = false
        var index = 0
        while index + word.count <= letters.count {
            if letters[index] == word[0], letters[index..<index + word.count].elementsEqual(word) {
                if index == 0 { return 0.85 + 0.12 * coverage }
                if text.wordStart[index] { return 0.72 + 0.1 * coverage }
                inside = true
            }
            index += 1
        }
        if let initials = scattered(word, in: text, startsOnly: true) { return 0.62 + 0.15 * initials }
        if inside { return 0.45 + 0.1 * coverage }
        return scattered(word, in: text, startsOnly: false).map { 0.05 + 0.35 * $0 }
    }

    /// Letters in order with gaps. With `startsOnly`, a gap may only be followed by the start of a word.
    /// Returns the share of letters that sit at a word start or follow the previous match directly.
    private static func scattered(_ word: [UInt16], in text: SearchText, startsOnly: Bool) -> Double? {
        let letters = text.letters, count = letters.count
        // Two rows of a table: the good letters so far when the previous or the current letter of the word is matched at that place.
        let result = withUnsafeTemporaryAllocation(of: Int.self, capacity: count * 2) { table -> Int in
            table.initialize(repeating: -1)
            var before = 0, current = count
            for (position, letter) in word.enumerated() {
                var reachable = position == 0 ? 0 : -1, matched = false
                for index in 0..<count {
                    var value = -1
                    if letters[index] == letter {
                        if position > 0, index > 0, table[before + index - 1] >= 0 { value = table[before + index - 1] + 1 }
                        if reachable >= 0, !startsOnly || text.wordStart[index] { value = max(value, reachable + (text.wordStart[index] ? 1 : 0)) }
                        matched = matched || value >= 0
                    }
                    if position > 0 { reachable = max(reachable, table[before + index]) }
                    table[current + index] = value
                }
                guard matched else { return -1 }
                swap(&before, &current)
            }
            return (0..<count).reduce(-1) { max($0, table[before + $1]) }
        }
        guard result >= 0 else { return nil }
        return Double(result) / Double(word.count)
    }
}

/// Learns what the user opens. Counts fade, so old habits make room for new ones.
public struct UsageRanking: Codable, Equatable, Sendable {
    private struct Use: Codable, Equatable, Sendable { var weight: Double; var at: Date }
    private var items: [String: Use] = [:]
    private var choices: [String: [String: Use]] = [:]
    private static let halfLife: TimeInterval = 14 * 86400

    public init() {}
    public var itemCount: Int { items.count }

    private static func faded(_ use: Use, at now: Date) -> Double { use.weight * pow(0.5, max(0, now.timeIntervalSince(use.at)) / halfLife) }
    private static func normalized(_ query: String) -> String { String(query.trimmingCharacters(in: .whitespaces).lowercased().prefix(24)) }

    public mutating func record(_ id: String, query: String, at now: Date = Date()) {
        items[id] = Use(weight: (items[id].map { Self.faded($0, at: now) } ?? 0) + 1, at: now)
        let query = Self.normalized(query)
        if !query.isEmpty {
            var options = choices[query] ?? [:]
            options[id] = Use(weight: (options[id].map { Self.faded($0, at: now) } ?? 0) + 1, at: now)
            choices[query] = options
        }
        if items.count > 500 { for (id, _) in items.sorted(by: { $0.value.at < $1.value.at }).prefix(items.count - 500) { items[id] = nil } }
        if choices.count > 500 {
            let oldest = choices.sorted { ($0.value.values.map(\.at).max() ?? .distantPast) < ($1.value.values.map(\.at).max() ?? .distantPast) }
            for (query, _) in oldest.prefix(choices.count - 500) { choices[query] = nil }
        }
    }

    /// What use adds to the score of each item, between 0 and 0.35. Items that were never used are missing and count as 0.
    public struct Boosts: Sendable {
        fileprivate var base: [String: Double]
        fileprivate var extra: [String: Double]
        public init(base: [String: Double] = [:], extra: [String: Double] = [:]) {
            self.base = base
            self.extra = extra
        }
        public subscript(id: String) -> Double { (base[id] ?? 0) + (extra[id] ?? 0) }
    }
    /// Base per-item usage boosts (14-day half-life), safe to cache across keystrokes.
    public func baseBoosts(at now: Date = Date()) -> [String: Double] {
        var values: [String: Double] = [:]
        values.reserveCapacity(items.count)
        for (id, use) in items { values[id] = 0.12 * (1 - exp(-Self.faded(use, at: now) / 4)) }
        return values
    }
    /// Query-specific learned boosts combined with precomputed base boosts so typing never recomputes 500 exponentials.
    public func boosts(for query: String, base: [String: Double], at now: Date = Date()) -> Boosts {
        let query = Self.normalized(query)
        guard !query.isEmpty, !choices.isEmpty else { return Boosts(base: base) }
        var learned: [String: Double] = [:]
        let same = choices[query]
        for (letters, options) in choices where letters.hasPrefix(query) {
            if letters == query { continue }
            for (id, use) in options where same?[id] == nil {
                learned[id] = max(learned[id] ?? 0, 0.1 * (1 - exp(-Self.faded(use, at: now))))
            }
        }
        if let same {
            for (id, use) in same { learned[id] = 0.23 * (1 - exp(-Self.faded(use, at: now))) }
        }
        return Boosts(base: base, extra: learned)
    }
    /// General use counts for little; the same choice for the same letters counts for much.
    public func boosts(for query: String, at now: Date = Date()) -> Boosts {
        boosts(for: query, base: baseBoosts(at: now), at: now)
    }

    /// Most used first, for the empty query.
    public func frequent(at now: Date = Date()) -> [String] {
        items.map { ($0.key, Self.faded($0.value, at: now)) }.filter { $0.1 > 0.05 }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }.map(\.0)
    }
    public mutating func forget(_ id: String) {
        items[id] = nil
        for query in choices.keys { choices[query]?[id] = nil }
    }
}
