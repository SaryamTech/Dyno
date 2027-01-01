import Foundation

/// Plain-English file filter parser for Spotlight queries, e.g.
/// "pdfs from last week over 5mb", "screenshots today", "large videos in downloads".
public struct SmartFileQuery: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Equatable, Sendable {
        case pdf, image, screenshot, video, audio, document, spreadsheet, presentation, code, archive, folder

        public var label: String {
            switch self {
            case .pdf: return "PDFs"
            case .image: return "Images"
            case .screenshot: return "Screenshots"
            case .video: return "Videos"
            case .audio: return "Audio"
            case .document: return "Documents"
            case .spreadsheet: return "Spreadsheets"
            case .presentation: return "Presentations"
            case .code: return "Code"
            case .archive: return "Archives"
            case .folder: return "Folders"
            }
        }

        public var spotlightPredicate: String {
            switch self {
            case .pdf:
                return "(kMDItemContentTypeTree == 'com.adobe.pdf' || kMDItemFSName == '*.pdf'cd)"
            case .image:
                return "kMDItemContentTypeTree == 'public.image'"
            case .screenshot:
                return "(kMDItemIsScreenCapture == 1 || (kMDItemContentTypeTree == 'public.image' && kMDItemFSName == '*Screenshot*'cd))"
            case .video:
                return "kMDItemContentTypeTree == 'public.movie'"
            case .audio:
                return "kMDItemContentTypeTree == 'public.audio'"
            case .document:
                return "(kMDItemContentTypeTree == 'com.adobe.pdf' || kMDItemContentTypeTree == 'public.text' || kMDItemContentTypeTree == 'org.openxmlformats.wordprocessingml.document' || kMDItemContentTypeTree == 'com.microsoft.word.doc' || kMDItemContentTypeTree == 'com.apple.iwork.pages.sffpages' || kMDItemContentTypeTree == 'com.apple.iwork.pages.pages')"
            case .spreadsheet:
                return "(kMDItemContentTypeTree == 'public.spreadsheet' || kMDItemContentTypeTree == 'public.comma-separated-values-text' || kMDItemContentTypeTree == 'org.openxmlformats.spreadsheetml.sheet' || kMDItemContentTypeTree == 'com.apple.iwork.numbers.sffnumbers' || kMDItemContentTypeTree == 'com.apple.iwork.numbers.numbers')"
            case .presentation:
                return "(kMDItemContentTypeTree == 'public.presentation' || kMDItemContentTypeTree == 'org.openxmlformats.presentationml.presentation' || kMDItemContentTypeTree == 'com.apple.iwork.keynote.sffkey' || kMDItemContentTypeTree == 'com.apple.iwork.keynote.key')"
            case .code:
                return "kMDItemContentTypeTree == 'public.source-code'"
            case .archive:
                return "(kMDItemContentTypeTree == 'public.archive' || kMDItemFSName == '*.dmg'cd || kMDItemFSName == '*.pkg'cd)"
            case .folder:
                return "kMDItemContentType == 'public.folder'"
            }
        }
    }

    public enum Folder: String, CaseIterable, Equatable, Sendable {
        case downloads, desktop, documents

        public var label: String { rawValue.capitalized }

        public func path(home: String = NSHomeDirectory()) -> String {
            switch self {
            case .downloads: return (home as NSString).appendingPathComponent("Downloads")
            case .desktop: return (home as NSString).appendingPathComponent("Desktop")
            case .documents: return (home as NSString).appendingPathComponent("Documents")
            }
        }
    }

    public var nameWords: [String] = []
    public var kind: Kind?
    public var folder: Folder?
    public var modifiedSince: Date?
    public var modifiedBefore: Date?
    public var minBytes: Int64?
    public var maxBytes: Int64?

    public var hasFilters: Bool {
        kind != nil || folder != nil || modifiedSince != nil || modifiedBefore != nil || minBytes != nil || maxBytes != nil
    }

    public init(
        nameWords: [String] = [],
        kind: Kind? = nil,
        folder: Folder? = nil,
        modifiedSince: Date? = nil,
        modifiedBefore: Date? = nil,
        minBytes: Int64? = nil,
        maxBytes: Int64? = nil
    ) {
        self.nameWords = nameWords
        self.kind = kind
        self.folder = folder
        self.modifiedSince = modifiedSince
        self.modifiedBefore = modifiedBefore
        self.minBytes = minBytes
        self.maxBytes = maxBytes
    }

    private static let kindTokens: [String: Kind] = [
        "pdf": .pdf, "pdfs": .pdf,
        "image": .image, "images": .image, "photo": .image, "photos": .image, "pic": .image, "pics": .image, "picture": .image, "pictures": .image, "png": .image, "jpg": .image, "jpeg": .image, "heic": .image, "webp": .image, "svg": .image, "gif": .image,
        "screenshot": .screenshot, "screenshots": .screenshot,
        "video": .video, "videos": .video, "movie": .video, "movies": .video, "clip": .video, "clips": .video, "mp4": .video, "mov": .video, "mkv": .video,
        "audio": .audio, "music": .audio, "song": .audio, "songs": .audio, "recording": .audio, "recordings": .audio, "mp3": .audio, "wav": .audio, "m4a": .audio, "flac": .audio,
        "doc": .document, "docs": .document, "document": .document, "documents": .document, "word": .document, "docx": .document, "pages": .document, "markdown": .document, "md": .document, "txt": .document, "text": .document, "rtf": .document,
        "sheet": .spreadsheet, "sheets": .spreadsheet, "spreadsheet": .spreadsheet, "spreadsheets": .spreadsheet, "excel": .spreadsheet, "xls": .spreadsheet, "xlsx": .spreadsheet, "csv": .spreadsheet, "numbers": .spreadsheet,
        "slide": .presentation, "slides": .presentation, "deck": .presentation, "decks": .presentation, "presentation": .presentation, "presentations": .presentation, "powerpoint": .presentation, "ppt": .presentation, "pptx": .presentation, "keynote": .presentation,
        "code": .code, "source": .code, "swift": .code, "python": .code, "py": .code, "js": .code, "ts": .code, "json": .code,
        "zip": .archive, "zips": .archive, "archive": .archive, "archives": .archive, "dmg": .archive, "pkg": .archive, "tar": .archive, "gz": .archive, "rar": .archive, "7z": .archive,
        "folder": .folder, "folders": .folder, "dir": .folder, "directory": .folder
    ]

    private static let fillerWords: Set<String> = [
        "from", "in", "on", "of", "my", "the", "all", "show", "find", "me",
        "modified", "changed", "created", "added", "downloaded", "file", "files", "named", "called", "with"
    ]

    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> SmartFileQuery {
        var working = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return SmartFileQuery() }

        var result = SmartFileQuery()
        let startOfToday = calendar.startOfDay(for: now)

        // 1. Explicit folder scopes: "in downloads", "from downloads", "on desktop", "in documents"
        if let match = working.firstMatch(of: #/(?i)\b(?:in|from|on)\s+(?:my\s+)?(downloads|desktop|documents)\b/#) {
            result.folder = Folder(rawValue: match.1.lowercased())
            working.removeSubrange(match.range)
        } else if let match = working.firstMatch(of: #/(?i)\b(downloads|desktop|documents)\s+folder\b/#) {
            result.folder = Folder(rawValue: match.1.lowercased())
            working.removeSubrange(match.range)
        }

        // 2. Size constraints: "over 5mb", "> 10kb", "under 2mb", "< 500kb", plus "large"/"huge"/"small"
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
        if result.minBytes == nil, let match = working.firstMatch(of: #/(?i)\b(huge|large|big)\b/#) {
            result.minBytes = match.1.lowercased() == "huge" ? 100_000_000 : 10_000_000
            working.removeSubrange(match.range)
        } else if result.maxBytes == nil, let match = working.firstMatch(of: #/(?i)\b(tiny|small)\b/#) {
            result.maxBytes = 100_000
            working.removeSubrange(match.range)
        }

        // 3. Date constraints: "last 3 days", "past 2 weeks", "today", "yesterday", "this/last/past week/month", "this year", "recent"
        if let match = working.firstMatch(of: #/(?i)\b(?:last|past)\s+(\d{1,3})\s*(h|hr|hrs|hour|hours|d|day|days|w|wk|wks|week|weeks|mo|mon|month|months)\b/#),
           let amount = Int(match.1), amount > 0 {
            let unit = match.2.lowercased()
            if unit.hasPrefix("h") { result.modifiedSince = now.addingTimeInterval(-TimeInterval(amount) * 3600) }
            else if unit.hasPrefix("w") { result.modifiedSince = calendar.date(byAdding: .day, value: -amount * 7, to: now) }
            else if unit.hasPrefix("mo") { result.modifiedSince = calendar.date(byAdding: .month, value: -amount, to: now) }
            else { result.modifiedSince = calendar.date(byAdding: .day, value: -amount, to: now) }
            working.removeSubrange(match.range)
        } else if let match = working.firstMatch(of: #/(?i)\b(today|yesterday|last\s+hour|past\s+hour|last\s+day|past\s+day|this\s+week|last\s+week|past\s+week|this\s+month|last\s+month|past\s+month|this\s+year|last\s+year|past\s+year|recent|recently)\b/#) {
            let phrase = match.1.lowercased().replacing(#/\s+/#, with: " ")
            switch phrase {
            case "today":
                result.modifiedSince = startOfToday
            case "yesterday":
                result.modifiedSince = calendar.date(byAdding: .day, value: -1, to: startOfToday)
                result.modifiedBefore = startOfToday
            case "last hour", "past hour":
                result.modifiedSince = now.addingTimeInterval(-3600)
            case "last day", "past day":
                result.modifiedSince = now.addingTimeInterval(-86_400)
            case "this week", "past week", "recent", "recently":
                result.modifiedSince = calendar.date(byAdding: .day, value: -7, to: startOfToday)
            case "last week":
                result.modifiedSince = calendar.date(byAdding: .day, value: -14, to: startOfToday)
            case "this month", "past month":
                result.modifiedSince = calendar.date(byAdding: .day, value: -30, to: startOfToday)
            case "last month":
                result.modifiedSince = calendar.date(byAdding: .day, value: -60, to: startOfToday)
            case "this year":
                result.modifiedSince = calendar.date(from: calendar.dateComponents([.year], from: now))
            case "last year", "past year":
                result.modifiedSince = calendar.date(byAdding: .year, value: -1, to: startOfToday)
            default: break
            }
            working.removeSubrange(match.range)
        }

        // 4. Kind token, bare folder token (only when combined with another filter), and remaining filename words
        let tokens = working.split(whereSeparator: \.isWhitespace).map(String.init)
        var words: [String] = []
        for token in tokens {
            let lower = token.lowercased()
            if let matchedKind = kindTokens[lower] {
                if result.kind == nil {
                    result.kind = matchedKind
                    continue
                }
                if result.kind == matchedKind {
                    // Consume redundant paired synonyms like "word docs", "excel sheets", "powerpoint slides", "png images".
                    continue
                }
            }
            if result.folder == nil, (lower == "downloads" || lower == "desktop"),
               tokens.count > 1 || result.hasFilters {
                result.folder = Folder(rawValue: lower)
                continue
            }
            if result.hasFilters && fillerWords.contains(lower) {
                continue
            }
            words.append(token)
        }

        if !result.hasFilters {
            result.nameWords = text.split(whereSeparator: \.isWhitespace).map(String.init)
        } else {
            // Re-strip any leading filler words that came before the kind token (e.g. "find pdfs", "show my screenshots")
            result.nameWords = words.filter { !fillerWords.contains($0.lowercased()) }
        }
        return result
    }

    /// Produces Spotlight MDQuery predicate clauses for the active filters (excluding name matching).
    /// Date filters match EITHER modification time OR Date Added so downloaded files with older author timestamps are always found.
    public func filterPredicates() -> [String] {
        var clauses: [String] = []
        if let kind { clauses.append(kind.spotlightPredicate) }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let since = modifiedSince, let before = modifiedBefore {
            let s = iso.string(from: since)
            let b = iso.string(from: before)
            clauses.append("((kMDItemFSContentChangeDate >= $time.iso(\(s)) && kMDItemFSContentChangeDate < $time.iso(\(b))) || (kMDItemDateAdded >= $time.iso(\(s)) && kMDItemDateAdded < $time.iso(\(b))))")
        } else if let since = modifiedSince {
            let stamp = iso.string(from: since)
            clauses.append("(kMDItemFSContentChangeDate >= $time.iso(\(stamp)) || kMDItemDateAdded >= $time.iso(\(stamp)))")
        } else if let before = modifiedBefore {
            let stamp = iso.string(from: before)
            clauses.append("(kMDItemFSContentChangeDate < $time.iso(\(stamp)) || kMDItemDateAdded < $time.iso(\(stamp)))")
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
