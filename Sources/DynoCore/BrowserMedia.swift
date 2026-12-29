import Foundation

public struct BrowserMediaTrack: Codable, Equatable, Sendable {
    public var title: String
    public var author: String
    public var paused: Bool
    public var position: Double
    public var duration: Double?
    public var url: String

    public var playbackActionSymbol: String { paused ? "play.fill" : "pause.fill" }
    public var playbackActionLabel: String { paused ? "Play" : "Pause" }
    public var playbackStateLabel: String { paused ? "Paused" : "Playing" }

    public init(title: String, author: String, paused: Bool, position: Double, duration: Double?, url: String) {
        self.title = String(title.prefix(1024))
        self.author = String(author.prefix(512))
        self.paused = paused
        self.position = position.isFinite ? max(0, position) : 0
        self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.url = String(url.prefix(4096))
    }
}

public struct BrowserMediaCommand: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable { case toggle, next, back, seek }
    public var id: String
    public var sessionID: String
    public var action: Action
    public var position: Double?
    public var createdAt: Date

    public init(sessionID: String, action: Action, position: Double? = nil, now: Date = Date()) {
        id = UUID().uuidString
        self.sessionID = sessionID
        self.action = action
        self.position = position
        createdAt = now
    }
}

public struct BrowserMediaPoll: Codable {
    public var sessionID: String
    public var track: BrowserMediaTrack?
    public var acknowledgementID: String?
    public var commandError: String?
}

public struct BrowserMediaSnapshot: Codable {
    public var sessionID: String
    public var updatedAt: Date
    public var track: BrowserMediaTrack?
    public var acknowledgementID: String?
    public var commandError: String?
}

public struct BrowserMediaReply: Codable {
    public var enabled: Bool
    public var command: BrowserMediaCommand?
}

public struct BrowserMediaMailbox {
    public let directory: URL
    public static let hostName = "com.dynoapp.media"
    public static let extensionID = "dyno-media@dynoapp.local"
    private let maximumBytes = 131072

    public init(directory: URL? = nil) {
        self.directory = directory ?? DynoFolders.support.appendingPathComponent("BrowserBridge", isDirectory: true)
    }

    public func enable(at now: Date = Date()) throws { try write(now, name: "enabled.json") }

    public func disable() {
        for name in ["enabled.json", "snapshot.json", "command.json"] {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    public func isEnabled(at now: Date = Date()) -> Bool {
        guard let heartbeat: Date = read("enabled.json") else { return false }
        return isFresh(heartbeat, at: now, seconds: 8)
    }

    public func snapshot(at now: Date = Date()) -> BrowserMediaSnapshot? {
        guard isEnabled(at: now), let snapshot: BrowserMediaSnapshot = read("snapshot.json"),
              isFresh(snapshot.updatedAt, at: now, seconds: 6) else { return nil }
        return snapshot
    }

    public func enqueue(_ command: BrowserMediaCommand) throws {
        if command.action == .seek, command.position?.isFinite != true { throw BrowserBridgeError.invalidCommand }
        guard let snapshot = snapshot(), snapshot.sessionID == command.sessionID else { throw BrowserBridgeError.disconnected }
        try write(command, name: "command.json")
    }

    public func cancel(_ command: BrowserMediaCommand) {
        guard let pending: BrowserMediaCommand = read("command.json"), pending.id == command.id else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("command.json"))
    }

    public func receive(_ poll: BrowserMediaPoll, at now: Date = Date()) throws -> BrowserMediaReply {
        guard isEnabled(at: now) else { return BrowserMediaReply(enabled: false, command: nil) }
        guard !poll.sessionID.isEmpty, poll.sessionID.count <= 128 else { throw BrowserBridgeError.invalidCommand }
        let track = poll.track.map { BrowserMediaTrack(title: $0.title, author: $0.author, paused: $0.paused, position: $0.position, duration: $0.duration, url: $0.url) }
        try write(BrowserMediaSnapshot(sessionID: poll.sessionID, updatedAt: now, track: track, acknowledgementID: poll.acknowledgementID, commandError: poll.commandError.map { String($0.prefix(1024)) }), name: "snapshot.json")
        let command: BrowserMediaCommand? = read("command.json")
        guard let command, command.sessionID == poll.sessionID,
              isFresh(command.createdAt, at: now, seconds: 6) else { return BrowserMediaReply(enabled: true, command: nil) }
        if command.id == poll.acknowledgementID {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent("command.json"))
            return BrowserMediaReply(enabled: true, command: nil)
        }
        return BrowserMediaReply(enabled: true, command: command)
    }

    private func isFresh(_ date: Date, at now: Date, seconds: Double) -> Bool {
        (0...seconds).contains(now.timeIntervalSince(date))
    }

    private func write<Value: Encodable>(_ value: Value, name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(value)
        guard data.count <= maximumBytes else { throw BrowserBridgeError.oversizedMessage }
        let path = directory.appendingPathComponent(name)
        try data.write(to: path, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
    }

    private func read<Value: Decodable>(_ name: String) -> Value? {
        let path = directory.appendingPathComponent(name)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path.path),
              let size = attributes[.size] as? NSNumber, size.intValue <= maximumBytes,
              let data = try? Data(contentsOf: path), data.count <= maximumBytes else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(Value.self, from: data)
    }
}

public enum BrowserBridgeError: LocalizedError {
    case invalidCommand, disconnected, oversizedMessage
    public var errorDescription: String? {
        switch self {
        case .invalidCommand: return "Invalid browser media command."
        case .disconnected: return "Zen’s media bridge is not connected. Load the Dyno extension in Zen and try again."
        case .oversizedMessage: return "Browser media message exceeds the safety limit."
        }
    }
}

public enum NativeMessageFraming {
    public static func read(from handle: FileHandle) throws -> Data? {
        guard let header = try readExactly(4, from: handle) else { return nil }
        let size = header.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset * 8) }
        guard size > 0, size <= 131072 else { throw BrowserBridgeError.oversizedMessage }
        guard let payload = try readExactly(Int(size), from: handle) else { throw BrowserBridgeError.invalidCommand }
        return payload
    }

    public static func write(_ payload: Data, to handle: FileHandle) throws {
        guard !payload.isEmpty, payload.count <= 131072 else { throw BrowserBridgeError.oversizedMessage }
        let size = UInt32(payload.count)
        try handle.write(contentsOf: Data((0..<4).map { UInt8(truncatingIfNeeded: size >> ($0 * 8)) }))
        try handle.write(contentsOf: payload)
    }

    private static func readExactly(_ count: Int, from handle: FileHandle) throws -> Data? {
        var data = Data()
        while data.count < count {
            let part = try handle.read(upToCount: count - data.count) ?? Data()
            guard !part.isEmpty else {
                if data.isEmpty { return nil }
                throw BrowserBridgeError.invalidCommand
            }
            data.append(part)
        }
        return data
    }
}
