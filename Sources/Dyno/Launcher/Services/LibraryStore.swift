import DynoCore
import Foundation

struct DynoError: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// What the user made in the launcher, and what the launcher learned. Two files, both private to this user.
@MainActor final class LibraryStore: ObservableObject {
    @Published private(set) var library: Library
    private(set) var usage: UsageRanking
    /// Increments on every usage change so cached rankings know when to refresh.
    private(set) var usageVersion = 0
    /// Called after every change made on this Mac.
    var edited: () -> Void = {}
    let folder: URL
    private(set) var problem: String?
    private var libraryFile: URL { folder.appendingPathComponent("library.json") }
    private var usageFile: URL { folder.appendingPathComponent("usage.json") }
    private var usageTask: Task<Void, Never>?
    private let disk = DispatchQueue(label: "com.Saryam.Dyno.library", qos: .utility)
    private var cachedBaseBoosts: (at: Date, values: [String: Double])?
    private var cachedFrequent: (at: Date, ids: [String])?

    init(folder: URL = DynoFolders.support.appendingPathComponent("Launcher", isDirectory: true)) {
        self.folder = folder
        library = .starter
        usage = (try? JSONDecoder().decode(UsageRanking.self, from: Data(contentsOf: folder.appendingPathComponent("usage.json")))) ?? UsageRanking()
        guard let data = try? Data(contentsOf: libraryFile) else { return }
        do { library = try JSONDecoder().decode(Library.self, from: data) }
        catch {
            // Never write over something that could not be read.
            let kept = folder.appendingPathComponent("library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: libraryFile, to: kept)
            problem = "The snippets and quicklinks file could not be read. It was kept as \(kept.lastPathComponent)."
        }
    }
    func edit(_ change: (inout Library) -> Void) {
        var copy = library
        change(&copy)
        guard copy != library else { return }
        library = copy
        save()
        edited()
    }
    /// Takes over the result of a sync or import.
    func replace(with library: Library) {
        guard library != self.library else { return }
        self.library = library
        save()
    }
    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try DynoFolders.writePrivate(encoder.encode(library), to: libraryFile)
            problem = nil
        } catch { problem = "Could not save the launcher library: \(error.localizedDescription)" }
    }

    func boosts(for query: String, at now: Date = Date()) -> UsageRanking.Boosts {
        let base: [String: Double]
        if let cached = cachedBaseBoosts, now.timeIntervalSince(cached.at) < 900 {
            base = cached.values
        } else {
            let computed = usage.baseBoosts(at: now)
            cachedBaseBoosts = (now, computed)
            base = computed
        }
        return usage.boosts(for: query, base: base, at: now)
    }
    func frequent(at now: Date = Date()) -> [String] {
        if let cached = cachedFrequent, now.timeIntervalSince(cached.at) < 900 { return cached.ids }
        let computed = usage.frequent(at: now)
        cachedFrequent = (now, computed)
        return computed
    }
    private func invalidateUsageCache() {
        usageVersion += 1
        cachedBaseBoosts = nil
        cachedFrequent = nil
    }
    func recordUse(_ id: String, query: String) { usage.record(id, query: query); invalidateUsageCache(); saveUsageSoon() }
    func forgetUse(_ id: String) { usage.forget(id); invalidateUsageCache(); saveUsageSoon() }
    func forgetAllUse() { usage = UsageRanking(); invalidateUsageCache(); saveUsageSoon() }
    private func saveUsageSoon() {
        usageTask?.cancel()
        usageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.saveUsage() }
        }
    }
    func saveUsage() {
        usageTask?.cancel()
        let snapshot = usage, file = usageFile
        disk.async {
            if let data = try? JSONEncoder().encode(snapshot) { try? DynoFolders.writePrivate(data, to: file) }
        }
    }
    /// Flushes all pending library and usage writes synchronously before Dyno quits.
    func saveNow() {
        saveUsage()
        disk.sync {}
    }
}
