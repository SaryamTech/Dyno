import Foundation

/// Text with placeholders such as {date}, {clipboard} or {argument name="City"}. Used by snippets, quicklinks and AI commands.
public struct PlaceholderText: Sendable {
    public struct Argument: Equatable, Sendable {
        public var name: String
        public var fallback: String?
        public init(name: String, fallback: String? = nil) { self.name = name; self.fallback = fallback }
    }
    public struct Context {
        public var clipboard = "", selection = ""
        public var arguments: [String: String] = [:]
        public var identifier: () -> String = { UUID().uuidString }
        let now: Date, locale: Locale, timeZone: TimeZone
        public init(now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) { self.now = now; self.locale = locale; self.timeZone = timeZone }
    }
    private struct Token: Sendable { var name: String; var attributes: [String: String]; var modifiers: [String] }
    private enum Part: Sendable { case text(String), token(Token) }
    private var parts: [Part] = []

    private static let names: Set<String> = ["date", "time", "datetime", "day", "clipboard", "selection", "uuid", "cursor", "argument", "query"]
    /// The names shown in the editors.
    public static let reference = [
        ("{clipboard}", "What was copied last"), ("{selection}", "The selected text"), ("{date}", "Today’s date"), ("{time}", "The time now"), ("{datetime}", "Date and time"), ("{day}", "Day of the week"),
        ("{date offset=\"+3d\" format=\"yyyy-MM-dd\"}", "Another day, in your own format"), ("{argument name=\"Name\"}", "Asks for a value"), ("{cursor}", "Where the cursor ends up"), ("{uuid}", "A new identifier"),
        ("{clipboard | uppercase}", "Also lowercase, trim, percent-encode")
    ]

    public init(_ source: String) {
        var text = ""
        var rest = Substring(source)
        while let open = rest.firstIndex(of: "{") {
            text += rest[..<open]
            rest = rest[open...]
            if let close = rest.firstIndex(of: "}"), let token = Self.token(rest[rest.index(after: open)..<close]) {
                if !text.isEmpty { parts.append(.text(text)); text = "" }
                parts.append(.token(token))
                rest = rest[rest.index(after: close)...]
            } else { text.append(rest.removeFirst()) }
        }
        text += rest
        if !text.isEmpty { parts.append(.text(text)) }
    }

    private static func token(_ body: Substring) -> Token? {
        let pieces = body.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let head = pieces.first, let name = head.prefixMatch(of: #/[a-z]+/#), names.contains(String(name.0)) else { return nil }
        var attributes: [String: String] = [:]
        var rest = head[name.range.upperBound...]
        while let attribute = rest.prefixMatch(of: #/\s+([a-z]+)\s*=\s*"([^"]*)"/#) {
            attributes[String(attribute.1)] = String(attribute.2)
            rest = rest[attribute.range.upperBound...]
        }
        guard rest.allSatisfy(\.isWhitespace) else { return nil }
        return Token(name: String(name.0), attributes: attributes, modifiers: Array(pieces.dropFirst()))
    }

    /// Each value to ask for, once, in reading order.
    public var arguments: [Argument] {
        var found: [Argument] = []
        for case .token(let token) in parts {
            guard let name = Self.argumentName(token), !found.contains(where: { $0.name == name }) else { continue }
            found.append(Argument(name: name, fallback: token.attributes["default"]))
        }
        return found
    }
    private static func argumentName(_ token: Token) -> String? {
        token.name == "query" ? "Query" : token.name == "argument" ? token.attributes["name"] ?? "Argument" : nil
    }
    public var usesSelection: Bool { parts.contains { if case .token(let token) = $0 { return token.name == "selection" }; return false } }

    /// Values are inserted as they are; placeholders inside them are not expanded again. In links, typed values are percent-encoded.
    public func expanded(_ context: Context, forLink: Bool = false) -> (text: String, charactersAfterCursor: Int?) {
        var text = ""
        var cursor: String.Index?
        for part in parts {
            switch part {
            case .text(let value): text += value
            case .token(let token):
                if token.name == "cursor" { cursor = cursor ?? text.endIndex; continue }
                var value = Self.value(token, context)
                for modifier in token.modifiers {
                    switch modifier {
                    case "uppercase": value = value.localizedUppercase
                    case "lowercase": value = value.localizedLowercase
                    case "trim": value = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    case "percent-encode": value = Self.encoded(value)
                    default: break
                    }
                }
                let encode = forLink && !token.modifiers.contains("raw") && !token.modifiers.contains("percent-encode")
                text += encode ? Self.encoded(value) : value
            }
        }
        return (text, cursor.map { text.distance(from: $0, to: text.endIndex) })
    }
    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? text
    }
    private static func value(_ token: Token, _ context: Context) -> String {
        if let name = argumentName(token) { return context.arguments[name].flatMap { $0.isEmpty ? nil : $0 } ?? token.attributes["default"] ?? "" }
        switch token.name {
        case "clipboard": return context.clipboard
        case "selection": return context.selection
        case "uuid": return context.identifier()
        default: break
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = context.timeZone
        var date = context.now
        for match in (token.attributes["offset"] ?? "").matches(of: #/([-+]?\d{1,6})\s*([mhdwMy])/#) {
            let units: [Substring: Calendar.Component] = ["m": .minute, "h": .hour, "d": .day, "w": .weekOfYear, "M": .month, "y": .year]
            if let amount = Int(match.1), let unit = units[match.2] { date = calendar.date(byAdding: unit, value: amount, to: date) ?? date }
        }
        let formatter = DateFormatter()
        formatter.locale = context.locale
        formatter.timeZone = context.timeZone
        if let format = token.attributes["format"] { formatter.dateFormat = format }
        else if token.name == "day" { formatter.dateFormat = "EEEE" }
        else {
            formatter.dateStyle = token.name == "time" ? .none : .medium
            formatter.timeStyle = token.name == "date" ? .none : .short
        }
        return formatter.string(from: date)
    }
}

/// Watches typed characters for snippet keywords. It holds no more text than the longest keyword needs.
public struct SnippetTrigger: Sendable {
    public struct Match: Equatable, Sendable { public var id: UUID; public var deleteCount: Int; public var delimiter: String }
    private let keywords: [(letters: [Character], id: UUID, immediate: Bool)]
    private let limit: Int
    private var held: [Character] = []
    public var heldCharacterCount: Int { held.count }

    public init(keywords: [String: UUID]) {
        func isWord(_ character: Character?) -> Bool { character.map { $0.isLetter || $0.isNumber } ?? false }
        // “;mail” cannot be part of an ordinary word, so it expands at once. “sig” waits until the word ends.
        self.keywords = keywords.filter { !$0.key.isEmpty }.map { (Array($0.key), $0.value, !isWord($0.key.first) || !isWord($0.key.last)) }.sorted { $0.0.count > $1.0.count }
        limit = self.keywords.first.map { $0.letters.count + 2 } ?? 0
    }
    public mutating func type(_ text: String) -> Match? {
        for character in text {
            held.append(character)
            if held.count > limit { held.removeFirst(held.count - limit) }
            let ended = !(character.isLetter || character.isNumber)
            for keyword in keywords {
                let tail = keyword.immediate ? 0 : 1
                guard keyword.immediate || ended, held.count >= keyword.letters.count + tail else { continue }
                let body = held.dropLast(tail)
                guard body.suffix(keyword.letters.count).elementsEqual(keyword.letters) else { continue }
                if let before = body.dropLast(keyword.letters.count).last, let first = keyword.letters.first, first.isLetter || first.isNumber, before.isLetter || before.isNumber { continue }
                held.removeAll()
                return Match(id: keyword.id, deleteCount: keyword.letters.count + tail, delimiter: tail == 1 ? String(character) : "")
            }
        }
        return nil
    }
    public mutating func backspace() { _ = held.popLast() }
    public mutating func reset() { held.removeAll() }
}
