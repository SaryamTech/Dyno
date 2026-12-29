import Foundation

/// What Dyno knows about newer versions of itself. They are the releases of the public repository.
public enum AppUpdate {
    public static let interval: TimeInterval = 86400

    public static func question(_ repository: String) -> URL { URL(string: "https://api.github.com/repos/\(repository)/releases/latest")! }
    /// Where people download it. Nothing in GitHub's answer can lead anywhere else.
    public static func page(_ repository: String) -> URL { URL(string: "https://github.com/\(repository)/releases/latest")! }

    /// “1.2.0” from the tag “v1.2.0”. Nothing if the answer is not a release of Dyno.
    public static func version(in answer: Data) -> String? {
        struct Release: Decodable { var tag_name: String }
        guard let tag = try? JSONDecoder().decode(Release.self, from: answer).tag_name else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return numbers(version) == nil ? nil : version
    }
    public static func isNewer(_ version: String, than other: String) -> Bool {
        guard let version = numbers(version), let other = numbers(other) else { return false }
        return other.lexicographicallyPrecedes(version)
    }
    /// Once a day. A clock that was set back does not stop it.
    public static func isDue(last: Date?, now: Date) -> Bool { last.map { abs(now.timeIntervalSince($0)) >= interval } ?? true }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { $0.count <= 6 && $0.allSatisfy { ("0"..."9").contains($0) } ? Int($0) : nil }
        return parts.count == 3 && numbers.count == 3 ? numbers : nil
    }
}
