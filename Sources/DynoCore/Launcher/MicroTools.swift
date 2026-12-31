import CryptoKit
import Foundation
import Security

/// Instant offline developer & daily micro-tools triggered directly in the launcher search bar.
public struct MicroToolResult: Equatable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var value: String
    public var secondaryLabel: String?
    public var secondaryValue: String?
    public var symbol: String
    public var kind: String
    public var isQRCode: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        value: String,
        secondaryLabel: String? = nil,
        secondaryValue: String? = nil,
        symbol: String,
        kind: String = "Tool",
        isQRCode: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.secondaryLabel = secondaryLabel
        self.secondaryValue = secondaryValue
        self.symbol = symbol
        self.kind = kind
        self.isQRCode = isQRCode
    }
}

public enum MicroTools {
    public static func evaluate(_ raw: String, now: Date = Date()) -> MicroToolResult? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()

        // 1. UUID generator: "uuid" / "guid"
        if lower == "uuid" || lower == "guid" {
            let value = UUID().uuidString.lowercased()
            return MicroToolResult(
                id: "micro:uuid",
                title: value,
                subtitle: "New UUID v4 · Return copies",
                value: value,
                secondaryLabel: "Copy uppercase",
                secondaryValue: value.uppercased(),
                symbol: "number.square",
                kind: "UUID"
            )
        }

        // 2. Cryptographic password generator: "pass", "pass 24", "password 16"
        if let match = text.wholeMatch(of: #/(?i)(?:pass|password)(?:\s+(\d{1,2}))?/#) {
            let length = min(64, max(8, match.1.flatMap { Int($0) } ?? 20))
            let strong = generatePassword(length: length, symbols: true)
            let alnum = generatePassword(length: length, symbols: false)
            return MicroToolResult(
                id: "micro:pass:\(length)",
                title: strong,
                subtitle: "\(length)-character random password · Return copies",
                value: strong,
                secondaryLabel: "Copy letters & digits only",
                secondaryValue: alnum,
                symbol: "key.fill",
                kind: "Password"
            )
        }

        // 3. Base64 encode/decode: "b64 <text>", "base64 <text>", "b64 decode <text>", "b64 encode <text>"
        if let payload = argument(for: ["base64", "b64"], in: text) {
            if let explicitDecode = argument(for: ["decode", "d"], in: payload),
               let decoded = decodeBase64(explicitDecode) {
                return MicroToolResult(id: "micro:b64", title: decoded, subtitle: "Base64 decoded", value: decoded, symbol: "chevron.left.forwardslash.chevron.right", kind: "Base64")
            }
            if let explicitEncode = argument(for: ["encode", "e"], in: payload) {
                let encoded = Data(explicitEncode.utf8).base64EncodedString()
                return MicroToolResult(id: "micro:b64", title: encoded, subtitle: "Base64 encoded", value: encoded, symbol: "chevron.left.forwardslash.chevron.right", kind: "Base64")
            }
            let encoded = Data(payload.utf8).base64EncodedString()
            if looksLikeBase64(payload), let decoded = decodeBase64(payload) {
                return MicroToolResult(
                    id: "micro:b64",
                    title: decoded,
                    subtitle: "Decoded Base64 · ⌘↩ copies encoded",
                    value: decoded,
                    secondaryLabel: "Copy Base64 encoded",
                    secondaryValue: encoded,
                    symbol: "chevron.left.forwardslash.chevron.right",
                    kind: "Base64"
                )
            }
            return MicroToolResult(id: "micro:b64", title: encoded, subtitle: "Base64 encoded", value: encoded, symbol: "chevron.left.forwardslash.chevron.right", kind: "Base64")
        }

        // 4. URL encode / decode: "url <text>", "urlencode <text>", "urldecode <text>"
        if let payload = argument(for: ["urldecode"], in: text) {
            let decoded = payload.removingPercentEncoding ?? payload
            return MicroToolResult(id: "micro:url", title: decoded, subtitle: "URL decoded", value: decoded, symbol: "link", kind: "URL")
        }
        if let payload = argument(for: ["urlencode", "url"], in: text) {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            let encoded = payload.addingPercentEncoding(withAllowedCharacters: allowed) ?? payload
            if payload.contains("%"), let decoded = payload.removingPercentEncoding, decoded != payload {
                return MicroToolResult(
                    id: "micro:url",
                    title: decoded,
                    subtitle: "URL decoded · ⌘↩ copies encoded",
                    value: decoded,
                    secondaryLabel: "Copy URL encoded",
                    secondaryValue: encoded,
                    symbol: "link",
                    kind: "URL"
                )
            }
            return MicroToolResult(id: "micro:url", title: encoded, subtitle: "URL encoded", value: encoded, symbol: "link", kind: "URL")
        }

        // 5. SHA-256 hash: "sha256 <text>", "hash <text>"
        if let payload = argument(for: ["sha256", "hash"], in: text) {
            let digest = SHA256.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
            return MicroToolResult(
                id: "micro:sha256",
                title: digest,
                subtitle: "SHA-256 hex digest",
                value: digest,
                secondaryLabel: "Copy uppercase",
                secondaryValue: digest.uppercased(),
                symbol: "number",
                kind: "SHA-256"
            )
        }

        // 6. QR code: "qr <text>"
        if let payload = argument(for: ["qr", "qrcode"], in: text) {
            return MicroToolResult(
                id: "micro:qr",
                title: "QR code for “\(payload.prefix(48))”",
                subtitle: "Return copies QR PNG · ⌘↩ saves to Desktop",
                value: payload,
                symbol: "qrcode",
                kind: "QR Code",
                isQRCode: true
            )
        }

        // 7. Word & character counter: "count <text>", "words <text>"
        if let payload = argument(for: ["count", "words"], in: text) {
            let words = payload.split { $0.isWhitespace || $0.isNewline }.count
            let chars = payload.count
            let bytes = payload.utf8.count
            let lines = payload.components(separatedBy: .newlines).count
            let summary = "\(words) \(words == 1 ? "word" : "words") · \(chars) chars · \(bytes) bytes"
            return MicroToolResult(
                id: "micro:count",
                title: summary,
                subtitle: "\(lines) \(lines == 1 ? "line" : "lines")",
                value: summary,
                secondaryLabel: "Copy character count",
                secondaryValue: "\(chars)",
                symbol: "textformat.123",
                kind: "Count"
            )
        }

        // 8. Unix epoch / timestamp converter: "epoch", "epoch 1700000000", "timestamp"
        if lower == "epoch" || lower == "timestamp" {
            let seconds = Int64(now.timeIntervalSince1970)
            let iso = ISO8601DateFormatter().string(from: now)
            return MicroToolResult(
                id: "micro:epoch",
                title: "\(seconds)",
                subtitle: "Unix timestamp (seconds) · \(iso)",
                value: "\(seconds)",
                secondaryLabel: "Copy ISO-8601",
                secondaryValue: iso,
                symbol: "clock",
                kind: "Timestamp"
            )
        }
        if let payload = argument(for: ["epoch", "timestamp"], in: text),
           let numeric = Double(payload) {
            let seconds = abs(numeric) > 10_000_000_000 ? numeric / 1000 : numeric
            let date = Date(timeIntervalSince1970: seconds)
            let iso = ISO8601DateFormatter().string(from: date)
            let local = date.formatted(date: .abbreviated, time: .standard)
            return MicroToolResult(
                id: "micro:epoch:\(payload)",
                title: local,
                subtitle: "UTC: \(iso)",
                value: iso,
                secondaryLabel: "Copy local date",
                secondaryValue: local,
                symbol: "clock",
                kind: "Timestamp"
            )
        }

        // 9. JSON pretty-printer & validator: "json <payload>" or raw {...} / [...]
        let jsonPayload: String?
        if let explicit = argument(for: ["json"], in: text) {
            jsonPayload = explicit
        } else if (text.hasPrefix("{") && text.hasSuffix("}") && text.count >= 4) || (text.hasPrefix("[") && text.hasSuffix("]") && text.count >= 4) {
            jsonPayload = text
        } else {
            jsonPayload = nil
        }
        if let jsonPayload {
            return formatJSON(jsonPayload)
        }

        return nil
    }

    private static func argument(for prefixes: [String], in text: String) -> String? {
        for prefix in prefixes {
            if text.count > prefix.count,
               text.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame {
                let nextIndex = text.index(text.startIndex, offsetBy: prefix.count)
                if text[nextIndex].isWhitespace {
                    let rest = text[nextIndex...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !rest.isEmpty { return rest }
                }
            }
        }
        return nil
    }

    private static func generatePassword(length: Int, symbols: Bool) -> String {
        let lower = Array("abcdefghijkmnopqrstuvwxyz")
        let upper = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
        let digits = Array("23456789")
        let extra = Array("!@#$%^&*-_=+?")
        let pool = lower + upper + digits + (symbols ? extra : [])

        func randomIndex(_ bound: Int) -> Int {
            var value: UInt32 = 0
            _ = SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt32>.size, &value)
            return Int(value % UInt32(bound))
        }

        var chars: [Character] = [
            lower[randomIndex(lower.count)],
            upper[randomIndex(upper.count)],
            digits[randomIndex(digits.count)]
        ]
        if symbols { chars.append(extra[randomIndex(extra.count)]) }
        while chars.count < length { chars.append(pool[randomIndex(pool.count)]) }

        // Fisher-Yates shuffle with SecRandomCopyBytes.
        for index in stride(from: chars.count - 1, through: 1, by: -1) {
            let swapIndex = randomIndex(index + 1)
            chars.swapAt(index, swapIndex)
        }
        return String(chars.prefix(length))
    }

    private static func looksLikeBase64(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 4, cleaned.count % 4 == 0 else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        guard cleaned.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        return cleaned.hasSuffix("=") || cleaned.count >= 8
    }

    private static func decodeBase64(_ text: String) -> String? {
        guard let data = Data(base64Encoded: text),
              let string = String(data: data, encoding: .utf8),
              !string.isEmpty,
              string.unicodeScalars.allSatisfy({ $0.value == 9 || $0.value == 10 || $0.value == 13 || ($0.value >= 32 && $0.value != 127) }) else {
            return nil
        }
        return string
    }

    private static func formatJSON(_ payload: String) -> MicroToolResult {
        do {
            let object = try JSONSerialization.jsonObject(with: Data(payload.utf8), options: [.fragmentsAllowed])
            let prettyData = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            let compactData = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            let pretty = String(data: prettyData, encoding: .utf8) ?? payload
            let compact = String(data: compactData, encoding: .utf8) ?? payload
            let lineCount = pretty.components(separatedBy: .newlines).count
            return MicroToolResult(
                id: "micro:json",
                title: "Valid JSON (\(lineCount) lines)",
                subtitle: "Return copies pretty JSON · ⌘↩ copies minified",
                value: pretty,
                secondaryLabel: "Copy minified JSON",
                secondaryValue: compact,
                symbol: "curlybraces",
                kind: "JSON"
            )
        } catch {
            return MicroToolResult(
                id: "micro:json",
                title: "Invalid JSON",
                subtitle: error.localizedDescription,
                value: payload,
                symbol: "exclamationmark.triangle",
                kind: "JSON"
            )
        }
    }
}
