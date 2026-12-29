import Foundation

public struct CalculatorAnswer: Equatable, Sendable {
    /// What was understood, for example “5 km in miles”.
    public var question: String
    public var result: String
    /// Where the answer comes from, when that matters.
    public var detail: String
    public var copyText: String
}

/// Answers sums, conversions and time questions typed into the search field. Anything else returns nil.
public struct Calculator: Sendable {
    private let locale: Locale
    private let rates: CurrencyRates?
    private let now: Date
    private let timeZone: TimeZone

    public init(locale: Locale = .current, rates: CurrencyRates? = nil, now: Date = Date(), timeZone: TimeZone = .current) {
        self.locale = locale; self.rates = rates; self.now = now; self.timeZone = timeZone
    }

    public func answer(_ input: String) -> CalculatorAnswer? {
        let text = Self.cleaned(input)
        guard (2...200).contains(text.count) else { return nil }
        if let place = text.wholeMatch(of: #/(?:what )?time in (.+)/#.ignoresCase())?.1 { return time(in: String(place)) }
        guard text.contains(where: { $0.isNumber || "πe".contains($0) }) || text.lowercased().contains("pi") else { return nil }
        for (left, right) in Self.conversions(text) {
            if let answer = convert(left, to: right, question: text) { return answer }
        }
        if let answer = bareUnit(text) { return answer }
        guard Self.looksLikeASum(text), let value = Expression.evaluate(text), let shown = Self.plain(value) else { return nil }
        return CalculatorAnswer(question: text, result: format(value), detail: "", copyText: shown)
    }

    /// True when the text asks for money to be converted and there are no rates yet.
    public func needsRates(_ input: String) -> Bool {
        rates == nil && Self.conversions(Self.cleaned(input)).contains { left, right in
            CurrencyRates.code(for: right) != nil && Self.money(left) != nil
        }
    }

    // MARK: Reading the question

    private static func cleaned(_ input: String) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("=") { text.removeFirst() }
        if text.hasSuffix("=") { text.removeLast() }
        return text.trimmingCharacters(in: .whitespaces)
    }
    /// Every way to split “10 in to cm” into a quantity and a target. The last keyword is tried first.
    private static func conversions(_ text: String) -> [(String, String)] {
        text.matches(of: #/\s+(?:to|in|into|as|->)(?=\s)/#.ignoresCase()).reversed().map { match in
            (String(text[..<match.range.lowerBound]), String(text[match.range.upperBound...]).trimmingCharacters(in: .whitespaces))
        }
    }
    private static func looksLikeASum(_ text: String) -> Bool {
        if text.wholeMatch(of: #/[-+]?[0-9.,]+/#) != nil || text.wholeMatch(of: #/\d{4}-\d{1,2}(-\d{1,2})?/#) != nil { return false }
        return text.contains(where: { "+-*/^×÷%!()−·".contains($0) }) || text.firstMatch(of: #/\b(?:mod|of|sqrt|sin|cos|tan|ln|log)\b|\d\s*(?:pi|π|e)\b|0[xb][0-9a-f]+/#.ignoresCase()) != nil
    }
    /// Reads “$100”, “100 usd” or “20+5 euros”.
    private static func money(_ text: String) -> (Double, String)? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let first = text.first, !first.isNumber, let code = CurrencyRates.code(for: String(first)), let value = Expression.evaluate(String(text.dropFirst())) { return (value, code) }
        guard let split = text.lastIndex(where: { $0.isNumber || $0 == ")" }) else { return nil }
        let after = text.index(after: split)
        guard let code = CurrencyRates.code(for: String(text[after...])), let value = Expression.evaluate(String(text[..<after])) else { return nil }
        return (value, code)
    }
    /// Reads one quantity, or a compound such as “5 ft 10 in”.
    private static func quantity(_ text: String) -> (Double, MeasureUnit)? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let split = text.lastIndex(where: { $0.isNumber || $0 == ")" }) {
            var after = text.index(after: split)
            // “5 m2” ends in a digit that belongs to the unit.
            if let unit = text.firstMatch(of: #/[a-zA-Zµ]+[23]$/#), let space = text[..<unit.range.lowerBound].lastIndex(where: { $0.isNumber || $0 == ")" }) { after = text.index(after: space) }
            if let unit = MeasureUnit.named(String(text[after...])), let value = Expression.evaluate(String(text[..<after])) { return (value, unit) }
        }
        var total = 0.0
        var unit: MeasureUnit?
        var rest = Substring(text)
        while let part = rest.prefixMatch(of: #/\s*([0-9]+(?:\.[0-9]+)?)\s*([a-zA-Z'"]+)/#) {
            guard let next = MeasureUnit.named(String(part.2)), let value = Double(part.1) else { return nil }
            if let unit { guard let converted = next.convert(value, to: unit) else { return nil }; total += converted } else { unit = next; total = value }
            rest = rest[part.range.upperBound...]
        }
        guard rest.allSatisfy(\.isWhitespace), let unit else { return nil }
        return (total, unit)
    }

    // MARK: Answers

    private func convert(_ left: String, to right: String, question: String) -> CalculatorAnswer? {
        if let base = ["hex": 16, "hexadecimal": 16, "binary": 2, "bin": 2, "octal": 8, "oct": 8, "decimal": 10, "dec": 10][right.lowercased()] {
            guard let value = Expression.evaluate(left), value == value.rounded(), abs(value) < 9e15 else { return nil }
            let digits = String(Int(abs(value)), radix: base, uppercase: true)
            let result = (value < 0 ? "-" : "") + [16: "0x", 2: "0b", 8: "0o", 10: ""][base]! + digits
            return CalculatorAnswer(question: question, result: result, detail: "", copyText: result)
        }
        if let target = CurrencyRates.code(for: right), let (amount, source) = Self.money(left), let rates, let value = rates.convert(amount, from: source, to: target) {
            let whole = ["JPY", "KRW", "ISK", "HUF", "IDR"].contains(target)
            let shown = value.formatted(.currency(code: target).presentation(.narrow).precision(.fractionLength(whole ? 0 : 2)).locale(locale))
            return CalculatorAnswer(question: question, result: shown, detail: "ECB reference rate, \(rates.date)", copyText: String(format: whole ? "%.0f" : "%.2f", value))
        }
        guard let target = MeasureUnit.named(right), let (value, unit) = Self.quantity(left), let converted = unit.convert(value, to: target) else { return nil }
        return measured(converted, target, question: question)
    }
    private func bareUnit(_ text: String) -> CalculatorAnswer? {
        guard let (value, unit) = Self.quantity(text), let target = unit.counterpart, let converted = unit.convert(value, to: target) else { return nil }
        return measured(converted, target, question: text)
    }
    private func measured(_ value: Double, _ unit: MeasureUnit, question: String) -> CalculatorAnswer? {
        guard let plain = Self.plain(value) else { return nil }
        return CalculatorAnswer(question: question, result: "\(format(value)) \(unit.symbol)", detail: "", copyText: plain)
    }

    private func time(in place: String) -> CalculatorAnswer? {
        let wanted = SearchText(place.trimmingCharacters(in: .whitespaces)).letters
        guard wanted.count > 1 else { return nil }
        let zones = TimeZone.knownTimeZoneIdentifiers
        func name(_ identifier: String) -> String { (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ") }
        let known = ["india": "Asia/Kolkata", "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "chennai": "Asia/Kolkata", "bangalore": "Asia/Kolkata", "bengaluru": "Asia/Kolkata", "california": "America/Los_Angeles", "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles", "boston": "America/New_York", "washington": "America/New_York", "japan": "Asia/Tokyo", "uk": "Europe/London", "germany": "Europe/Berlin", "france": "Europe/Paris", "china": "Asia/Shanghai", "beijing": "Asia/Shanghai", "utc": "UTC", "gmt": "UTC"]
        let lowered = place.trimmingCharacters(in: .whitespaces).lowercased()
        let match = known[lowered] ?? zones.first { SearchText(name($0)).letters == wanted } ?? zones.first { wanted.count > 2 && SearchText(name($0)).letters.starts(with: wanted) }
        guard let match, let zone = TimeZone(identifier: match) else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = zone
        let seconds = zone.secondsFromGMT(for: now) - timeZone.secondsFromGMT(for: now)
        let hours = Double(abs(seconds)) / 3600
        let amount = hours == hours.rounded() ? "\(Int(hours))" : String(format: "%g", hours)
        let difference = seconds == 0 ? "same time as here" : "\(amount) hour\(hours == 1 ? "" : "s") \(seconds > 0 ? "ahead" : "behind")"
        let title = known[lowered] == nil ? name(match) : place.trimmingCharacters(in: .whitespaces).capitalized
        let result = now.formatted(style)
        return CalculatorAnswer(question: "Time in \(title)", result: result, detail: "\(title), \(difference)", copyText: result)
    }

    // MARK: Numbers

    /// Ten significant digits: enough to be useful, few enough to hide binary rounding.
    private static func plain(_ value: Double) -> String? {
        guard value.isFinite else { return nil }
        if value == value.rounded(), abs(value) < 9_007_199_254_740_992 { return String(Int(value)) }
        if abs(value) >= 1e15 || abs(value) < 1e-6 { return scientific(value) }
        var text = String(format: "%.\(max(0, 9 - Int(log10(abs(value)).rounded(.down))))f", value)
        while text.contains("."), let last = text.last, last == "0" || last == "." { text.removeLast(); if last == "." { break } }
        return text == "-0" ? "0" : text
    }
    private static func scientific(_ value: Double) -> String {
        let parts = String(format: "%.9e", value).split(separator: "e")
        var mantissa = String(parts[0])
        while mantissa.contains("."), let last = mantissa.last, last == "0" || last == "." { mantissa.removeLast(); if last == "." { break } }
        return "\(mantissa)e\(Int(parts[1]) ?? 0)"
    }
    private func format(_ value: Double) -> String {
        guard let plain = Self.plain(value), !plain.contains("e"), let exact = Decimal(string: plain, locale: Locale(identifier: "en_US_POSIX")) else { return Self.plain(value) ?? "" }
        return exact.formatted(.number.precision(.fractionLength(0...15)).locale(locale))
    }
}

/// A small recursive parser. Percent follows everyday use: 100 + 15% is 115.
struct Expression {
    private struct Failure: Error {}
    private enum Token: Equatable { case number(Double), symbol(Character), word(String) }
    private var tokens: [Token]
    private var position = 0
    private var depth = 0

    static func evaluate(_ text: String) -> Double? {
        guard let tokens = tokenize(text), !tokens.isEmpty else { return nil }
        var parser = Expression(tokens: tokens)
        guard let value = try? parser.sum(), parser.position == parser.tokens.count, value.isFinite else { return nil }
        return value
    }
    private init(tokens: [Token]) { self.tokens = tokens }

    private static func tokenize(_ text: String) -> [Token]? {
        var tokens: [Token] = []
        var rest = Substring(text)
        var parentheses = 0
        while let character = rest.first {
            if character.isWhitespace { rest.removeFirst(); continue }
            if let match = rest.prefixMatch(of: #/0x([0-9a-f]+)/#.ignoresCase()) {
                guard let value = Int(match.1, radix: 16) else { return nil }
                tokens.append(.number(Double(value))); rest = rest[match.range.upperBound...]; continue
            }
            if let match = rest.prefixMatch(of: #/0b([01]+)/#.ignoresCase()) {
                guard let value = Int(match.1, radix: 2) else { return nil }
                tokens.append(.number(Double(value))); rest = rest[match.range.upperBound...]; continue
            }
            // Outside brackets a comma groups thousands; inside, it separates arguments unless the grouping is unmistakable.
            if let match = rest.prefixMatch(of: #/(?:[0-9]{1,3}(?:,[0-9]{3})+(?![0-9])|[0-9]+)(?:\.[0-9]*)?|\.[0-9]+/#) {
                var digits = String(match.0)
                rest = rest[match.range.upperBound...]
                if let exponent = rest.prefixMatch(of: #/e[-+]?[0-9]+/#.ignoresCase()) { digits += exponent.0; rest = rest[exponent.range.upperBound...] }
                guard let value = Double(digits.replacingOccurrences(of: ",", with: "")) else { return nil }
                tokens.append(.number(value)); continue
            }
            if character.isLetter {
                let word = rest.prefix(while: \.isLetter)
                tokens.append(.word(word.lowercased())); rest = rest[word.endIndex...]; continue
            }
            let symbol: Character = ["×": "*", "·": "*", "÷": "/", "−": "-"][character] ?? character
            guard "+-*/^()%!,".contains(symbol) else { return nil }
            if symbol == "(" { parentheses += 1 } else if symbol == ")" { parentheses -= 1 }
            if symbol == "," && parentheses <= 0 { return nil }
            tokens.append(.symbol(symbol)); rest.removeFirst()
        }
        return tokens
    }

    private var next: Token? { position < tokens.count ? tokens[position] : nil }
    private mutating func take(_ symbol: Character) -> Bool { if next == .symbol(symbol) { position += 1; return true }; return false }

    private mutating func sum() throws -> Double {
        depth += 1
        defer { depth -= 1 }
        guard depth < 60 else { throw Failure() }
        var value = try product()
        while true {
            let sign: Double
            if take("+") { sign = 1 } else if take("-") { sign = -1 } else { return value }
            let start = position
            let right = try product()
            // “+ 15%” means fifteen percent of what stands before it.
            let isPercentage = position - start == 2 && tokens[position - 1] == .symbol("%")
            value += sign * (isPercentage ? value * right : right)
        }
    }
    private mutating func product() throws -> Double {
        var value = try signed()
        while let token = next {
            switch token {
            case .symbol("*"): position += 1; value *= try signed()
            case .symbol("/"): position += 1; value /= try signed()
            case .word("mod"): position += 1; value = value.truncatingRemainder(dividingBy: try signed())
            case .word("of"): position += 1; value *= try signed()
            case .symbol("("), .word: value *= try power()
            default: return value
            }
        }
        return value
    }
    private mutating func signed() throws -> Double {
        if take("-") { return -(try signed()) }
        if take("+") { return try signed() }
        return try power()
    }
    private mutating func power() throws -> Double {
        let base = try postfix()
        return take("^") ? pow(base, try signed()) : base
    }
    private mutating func postfix() throws -> Double {
        var value = try primary()
        while true {
            if take("%") { value /= 100 }
            else if take("!") {
                guard value >= 0, value <= 170, value == value.rounded() else { throw Failure() }
                value = value < 2 ? 1 : (2...Int(value)).reduce(1) { $0 * Double($1) }
            } else { return value }
        }
    }
    private mutating func primary() throws -> Double {
        guard let token = next else { throw Failure() }
        position += 1
        switch token {
        case .number(let value): return value
        case .symbol("("):
            let value = try sum()
            guard take(")") else { throw Failure() }
            return value
        case .word(let name):
            if let constant = ["pi": Double.pi, "π": .pi, "e": M_E, "tau": 2 * .pi][name] { return constant }
            var arguments: [Double] = []
            if take("(") {
                repeat { arguments.append(try sum()) } while take(",")
                guard take(")") else { throw Failure() }
            } else { arguments = [try power()] }
            if name == "max" { return arguments.max()! }
            if name == "min" { return arguments.min()! }
            if name == "round", arguments.count == 2 { let scale = pow(10, arguments[1]); return (arguments[0] * scale).rounded() / scale }
            guard arguments.count == 1, let function = Self.functions[name] else { throw Failure() }
            return function(arguments[0])
        default: throw Failure()
        }
    }
    private static let functions: [String: @Sendable (Double) -> Double] = [
        "sqrt": { $0.squareRoot() }, "cbrt": { cbrt($0) }, "abs": { abs($0) }, "sin": { sin($0) }, "cos": { cos($0) }, "tan": { tan($0) },
        "asin": { asin($0) }, "acos": { acos($0) }, "atan": { atan($0) }, "ln": { log($0) }, "log": { log10($0) }, "exp": { exp($0) },
        "round": { $0.rounded() }, "floor": { floor($0) }, "ceil": { ceil($0) }
    ]
}
