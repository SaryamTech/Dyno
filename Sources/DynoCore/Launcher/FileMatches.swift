import Foundation

/// Which of the files Spotlight names are worth showing, and in what order.
public enum FileMatches {
    /// Leaves out what programs keep for themselves: the Library, hidden folders and installed packages.
    public static func isOffered(_ path: String, home: String) -> Bool {
        !path.hasPrefix(home + "/Library/") && !path.contains("/node_modules/") && !path.contains("/.")
    }
    /// The best names first; among equals the order they came in, which is newest first.
    public static func ranked(_ paths: [String], for text: String, limit: Int = 80) -> [String] {
        let query = SearchQuery(text)
        var seen = Set<String>(), found: [(path: String, score: Double)] = []
        for path in paths where seen.insert(path).inserted {
            // Letters scattered over a name are no match here: Spotlight looks for whole runs of letters as well.
            guard let score = query.score(SearchText((path as NSString).lastPathComponent)), score >= 0.42 else { continue }
            found.append((path, score - min(0.1, Double(found.count) / 4000)))
        }
        return found.sorted { $0.score > $1.score }.prefix(limit).map(\.path)
    }
}
