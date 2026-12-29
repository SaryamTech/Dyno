import Foundation

/// What the system says is playing, and when it said so.
///
/// The media helper reports once as a plain object, or as a stream of lines. Both are decoded here.
public struct SystemMediaSnapshot: Decodable {
    public let title: String?
    public let artist: String?
    public let album: String?
    public let playing: Bool
    public let bundleIdentifier: String?
    public let parentApplicationBundleIdentifier: String?
    public let processIdentifier: Int?
    public let duration: Double?
    private let elapsed: Double
    private let measuredAt: Date
    private let rate: Double

    private enum CodingKeys: String, CodingKey {
        case title, artist, album, playing, bundleIdentifier, parentApplicationBundleIdentifier, processIdentifier, playbackRate
        case elapsedTime, elapsedTimeNow, duration
        case elapsedTimeMicros, durationMicros, timestampEpochMicros
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func seconds(_ key: CodingKeys) throws -> Double? {
            try values.decodeIfPresent(Double.self, forKey: key).map { $0 / 1_000_000 }
        }
        title = try values.decodeIfPresent(String.self, forKey: .title)
        artist = try values.decodeIfPresent(String.self, forKey: .artist)
        album = try values.decodeIfPresent(String.self, forKey: .album)
        playing = try values.decodeIfPresent(Bool.self, forKey: .playing) ?? false
        bundleIdentifier = try values.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        parentApplicationBundleIdentifier = try values.decodeIfPresent(String.self, forKey: .parentApplicationBundleIdentifier)
        processIdentifier = try values.decodeIfPresent(Int.self, forKey: .processIdentifier)
        duration = try values.decodeIfPresent(Double.self, forKey: .duration) ?? seconds(.durationMicros)
        rate = try values.decodeIfPresent(Double.self, forKey: .playbackRate) ?? 1
        let reported = try values.decodeIfPresent(Double.self, forKey: .elapsedTime) ?? seconds(.elapsedTimeMicros)
        let current = try values.decodeIfPresent(Double.self, forKey: .elapsedTimeNow)
        elapsed = (playing ? current ?? reported : reported ?? current) ?? 0
        measuredAt = try seconds(.timestampEpochMicros).map(Date.init(timeIntervalSince1970:)) ?? Date()
    }

    private struct StreamLine: Decodable {
        let payload: SystemMediaSnapshot
    }

    /// Reads one line of the helper's stream. Nil means that nothing is playing.
    public static func streamed(_ line: Data) throws -> SystemMediaSnapshot? {
        let snapshot = try JSONDecoder().decode(StreamLine.self, from: line).payload
        return snapshot.title == nil ? nil : snapshot
    }

    public var applicationIdentifier: String? { parentApplicationBundleIdentifier ?? bundleIdentifier }
    public var identity: String { "\(processIdentifier ?? 0)|\(applicationIdentifier ?? "")|\(title ?? "")" }

    /// The track with its position at a moment, or as reported when no moment is given.
    public func track(sourceName: String, at date: Date? = nil) -> BrowserMediaTrack? {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        let passed = playing ? max(0, (date ?? measuredAt).timeIntervalSince(measuredAt)) * max(0, rate) : 0
        let position = max(0, elapsed + passed)
        let finiteDuration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let author = [artist, album].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? sourceName
        return BrowserMediaTrack(title: title, author: author, paused: !playing, position: min(position, finiteDuration ?? position), duration: finiteDuration, url: "")
    }
}
