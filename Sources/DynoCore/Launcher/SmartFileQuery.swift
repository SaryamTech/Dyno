import Foundation

/// Plain-English file filter parser for Spotlight queries, e.g. "pdfs from last week over 5mb".
public struct SmartFileQuery: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Equatable, Sendable {
        case pdf, image, screenshot, video, audio, document, code, archive, folder

        public var label: String {
            switch self {
            case .pdf: return "PDFs"
            case .image: return "Images"
            case .screenshot: return "Screenshots"
            case .video: return "Videos"
            case .audio: return "Audio"
            case .document: return "Documents"
            case .code: return "Code"
            case .archive: return "Archives"
            case .folder: return "Folders"
            }
        }

        public var spotlightPredicate: String {
            switch self {
            case .pdf: return "kMDItemContentTypeTree == 'com.adobe.pdf'"
            case .image: return "kMDItemContentTypeTree == 'public.image'"
            case .screenshot: return "(kMDItemIsScreenCapture == 1 || (kMDItemContentTypeTree == 'public.image' && kMDItemFSName == '*Screenshot*'cd))"
            case .video: return "kMDItemContentTypeTree == 'public.movie'"
            case .audio: return "kMDItemContentTypeTree == 'public.audio'"
            case .document: return "(kMDItemContentTypeTree == 'public.content' && (kMDItemContentTypeTree == 'com.adobe.pdf' || kMDItemContentTypeTree == 'public.text' || kMDItemContentTypeTree == 'org.openxmlformats.wordprocessingml.document' || kMDItemContentTypeTree == 'com.apple.iwork.pages.sffpages'))"
            case .code: return "kMDItemContentTypeTree == 'public.source-code'"
            case .archive: return "kMDItemContentTypeTree == 'public.archive'"
            case .folder: return "kMDItemContentType == 'public.folder'"
            }
        }
    }

    public var nameWords: [String] = []
    public var kind: Kind?
    public var modifiedSince: Date?
    public var modifiedBefore: Date?
    public var minBytes: Int64?
    public var maxBytes: Int64?

    public var hasFilters: Bool {
        kind != nil || modifiedSince != nil || modifiedBefore != nil || minBytes != nil || maxBytes != nil
    }

    public init(
        nameWords: [String] = [],
        kind: Kind? = nil,
        modifiedSince: Date? = nil,
        modifiedBefore: Date? = nil,
        minBytes: Int64? = nil,
        maxBytes: Int64? = nil
    ) {
        self.nameWords = nameWords
        self.kind = kind
        self.modifiedSince = modifiedSince
        self.modifiedBefore = modifiedBefore
        self.minBytes = minBytes
        self.maxBytes = maxBytes
    }

    private static let kindTokens: [String: Kind] = [
        "pdf": .pdf, "pdfs": .pdf,
        "image": .image, "images": .image, "photo": .image, "photos": .image, "picture": .image, "pictures": .image, "png": .image, "jpg": .image, "jpeg": .image, "heic": .image,
        "screenshot": .screenshot, "screenshots": .screenshot,
        "video": .video, "videos": .video, "movie": .video, "movies": .video, "mp4": .video, "mov": .video,
        "audio": .audio, "music": .audio, "mp3": .audio, "wav": .audio, "m4a": .audio,
        "doc": .document, "docs": .document, "document": .document, "documents": .document,
        "code": .code, "source": .code,
        "zip": .archive, "zips": .archive, "archive": .archive, "archives": .archive,
        "folder": .folder, "folders": .folder, "dir": .folder, "directory": .folder
    ]

    private static let fillerWords: Set<String> = ["from", "in", "modified", "changed", "created", "file", "files", "named", "called", "with"]

    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> SmartFileQuery {
        var working = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return SmartFileQuery() }

        var result = SmartFileQuery()
        let startOfToday = calendar.startOfDay(for: now)

        // 1. Size constraints: "over 5mb", "> 10kb", "under 2mb", "< 500kb", "larger than 1gb"
        let sizeRegex = #/(?i)\b(over|above|larger\s+than|bigger\s+than|more\s+than|under|below|smaller\s+than|less\s+than)\s+(\d+(?:\.\d+)?)\s*(b|kb|mb|gb)\b/#
        while let match = working.firstMatch(of: sizeRegex) {
            let op = match.1.lowercased()
            if let value = Double(match.2) {
                let bytes = Int64((value * multiplier(for: match.3.lowercased())).rounded())
                if op.hasPrefix("over") || op.hasPrefix("above") || op.hasPrefix("larger") || op.hasPrefix("bigger") || op.hasPrefix("more") {
                    result.minBytes = bytes
                } else {
                    result.maxBytes = bytes
                }
            }
            working.removeSubrange(match.range)
        }
        let symbolSizeRegex = #/(?i)([><])\s*(\d+(?:\.\d+)?)\s*(b|kb|mb|gb)\b/#
        while let match = working.firstMatch(of: symbolSizeRegex) {
            if let value = Double(match.2) {
                let bytes = Int64((value * multiplier(for: match.3.lowercased())).rounded())
                if match.1 == ">" { result.minBytes = bytes } else { result.maxBytes = bytes }
            }
            working.removeSubrange(match.range)
        }

        // 2. Date constraints: "last 3 days", "past 2 hours", "today", "yesterday", "this week", "last week", "this month", "last month"
        if let match = working.firstMatch(of: #/(?i)\b(?:last|past)\s+(\d{1,3})\s*(h|hr|hrs|hour|hours|d|day|days|w|wk|wks|week|weeks)\b/#),
           let amount = Int(match.1), amount > 0 {
            let unit = match.2.lowercased()
            if unit.hasPrefix("h") { result.modifiedSince = now.addingTimeInterval(-TimeInterval(amount) * 3600) }
            else if unit.hasPrefix("w") { result.modifiedSince = calendar.date(byAdding: .day, value: -amount * 7, to: now) }
            else { result.modifiedSince = calendar.date(byAdding: .day, value: -amount, to: now) }
            working.removeSubrange(match.range)
        } else if let match = working.firstMatch(of: #/(?i)\b(today|yesterday|this\s+week|last\s+week|this\s+month|last\s+month)\b/#) {
            let phrase = match.1.lowercased().replacing(#/\s+/#, with: " ")
            switch phrase {
            case "today":
                result.modifiedSince = startOfToday
            case "yesterday":
                result.modifiedSince = calendar.date(byAdding: .day, value: -1, to: startOfToday)
                result.modifiedBefore = startOfToday
            case "this week":
                result.modifiedSince = calendar.date(byAdding: .day, value: -7, to: startOfToday)
            case "last week":
                result.modifiedSince = calendar.date(byAdding: .day, value: -14, to: startOfToday)
            case "this month":
                result.modifiedSince = calendar.date(byAdding: .day, value: -30, to: startOfToday)
            case "last month":
                result.modifiedSince = calendar.date(byAdding: .day, value: -60, to: startOfToday)
            default: break
            }
            working.removeSubrange(match.range)
        }

        // 3. Kind token + remaining filename words
        let tokens = working.split(whereSeparator: \.isWhitespace).map(String.init)
        var words: [String] = []
        for token in tokens {
            let lower = token.lowercased()
            if result.kind == nil, let matchedKind = kindTokens[lower] {
                result.kind = matchedKind
                continue
            }
            if result.hasFilters && fillerWords.contains(lower) {
                continue
            }
            words.append(token)
        }
        // If no filter was matched at all, keep original words untouched (don't drop words like "from" in ordinary searches).
        if !result.hasFilters {
            result.nameWords = text.split(whereSeparator: \.isWhitespace).map(String.init)
        } else {
            result.nameWords = words
        }
        return result
    }

    /// Produces Spotlight MDQuery predicate clauses for the active filters (excluding name matching).
    public func filterPredicates() -> [String] {
        var clauses: [String] = []
        if let kind { clauses.append(kind.spotlightPredicate) }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let since = modifiedSince {
            clauses.append("kMDItemFSContentChangeDate >= $time.iso(\(iso.string(from: since)))")
        }
        if let before = modifiedBefore {
            clauses.append("kMDItemFSContentChangeDate < $time.iso(\(iso.string(from: before)))")
        }
        if let minBytes { clauses.append("kMDItemFSSize >= \(minBytes)") }
        if let maxBytes { clauses.append("kMDItemFSSize <= \(maxBytes)") }
        return clauses
    }

    private static func multiplier(for unit: String) -> Double {
        switch unit {
        case "kb": return 1_000
        case "mb": return 1_000_000
        case "gb": return 1_000_000_000
        default: return 1
        }
    }
}
