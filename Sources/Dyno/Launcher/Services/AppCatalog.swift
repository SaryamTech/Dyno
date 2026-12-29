import AppKit
import DynoCore

struct InstalledApp: Sendable {
    var path, name, bundle: String
    var search: SearchEntry
}

/// The apps on this Mac. The folders are read in the background and again when one of them has changed.
@MainActor final class AppCatalog {
    private(set) var apps: [InstalledApp] = []
    var changed: () -> Void = {}
    private var stamp: [String: Date] = [:]
    private var scanning = false
    private var lastChecked = -Double.infinity
    private let folders: [String]
    nonisolated static let standardFolders = [
        "/Applications", "/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices/Applications", NSHomeDirectory() + "/Applications", "/Applications/Utilities"
    ]
    init(folders: [String] = AppCatalog.standardFolders) { self.folders = folders }

    func refresh(force: Bool = false) {
        guard !scanning else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastChecked > 3 else { return }
        lastChecked = now
        scanning = true
        let folders = folders, previous = stamp
        Task {
            let result = await Task.detached(priority: .utility) { () -> ([String: Date], [InstalledApp])? in
                let current = Self.dates(folders)
                guard force || current != previous else { return nil }
                return (current, Self.scan(folders))
            }.value
            scanning = false
            guard let (current, found) = result else { return }
            stamp = current
            apps = found
            changed()
            // Warm icons gently in small batches so opening or scrolling never contends with icon decoding.
            let paths = found.map(\.path)
            Task(priority: .utility) { @MainActor in
                for (index, path) in paths.enumerated() {
                    _ = IconCache.shared.icon(for: path)
                    if index % 8 == 7 { try? await Task.sleep(for: .milliseconds(12)) }
                }
            }
        }
    }
    nonisolated private static func dates(_ folders: [String]) -> [String: Date] {
        Dictionary(folders.compactMap { folder in (try? FileManager.default.attributesOfItem(atPath: folder)[.modificationDate] as? Date).map { (folder, $0) } }) { first, _ in first }
    }
    nonisolated static func scan(_ folders: [String]) -> [InstalledApp] {
        let files = FileManager.default
        var paths = ["/System/Library/CoreServices/Finder.app"]
        for folder in folders {
            for name in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
                let path = folder + "/" + name
                if name.hasSuffix(".app") { paths.append(path); continue }
                // One level deeper, for suites that keep their apps in a folder.
                var isFolder: ObjCBool = false
                guard folder != "/System/Applications", files.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { continue }
                paths += ((try? files.contentsOfDirectory(atPath: path)) ?? []).filter { $0.hasSuffix(".app") }.map { path + "/" + $0 }
            }
        }
        var seen: Set<String> = []
        return paths.compactMap { path in
            guard seen.insert(path).inserted, let bundle = Bundle(path: path) else { return nil }
            var name = files.displayName(atPath: path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            let words = [file, bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""].filter { !$0.isEmpty && $0 != name }
            return InstalledApp(path: path, name: name, bundle: bundle.bundleIdentifier ?? "", search: SearchEntry(title: name, keywords: words))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
