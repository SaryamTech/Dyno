import Foundation

/// Where Dyno keeps its data. `DYNO_DATA_DIR` points development and test runs at another folder. A release has no such switch.
public enum DynoFolders {
    #if DYNO_RELEASE
    public static let override: String? = nil
    #else
    public static let override = ProcessInfo.processInfo.environment["DYNO_DATA_DIR"].flatMap { $0.isEmpty ? nil : $0 }
    #endif
    public static let support = override.map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Dyno", isDirectory: true)

    /// Creates a folder only this user can read, and returns it.
    @discardableResult public static func preparePrivate(_ folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }

    /// Writes a file atomically and leaves it readable by this user only.
    public static func writePrivate(_ data: Data, to file: URL) throws {
        try preparePrivate(file.deletingLastPathComponent())
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
