import CoreServices
import DynoCore
import Foundation

/// File search over Spotlight with plain-English filters (e.g. "pdfs from last week over 5mb", "pdfs in downloads").
@MainActor final class FileSearch {
    /// One question to the index. `run` blocks until it is answered or stopped.
    struct Job: Sendable {
        var run: @Sendable () -> [String]
        var stop: @Sendable () -> Void
    }
    /// Shorter plain-name texts match a large part of the disk and keep Spotlight busy for seconds.
    nonisolated static let enough = 3
    private(set) var paths: [String] = []
    private(set) var isSearching = false
    /// Protected folders (Downloads, Documents, Desktop) that macOS TCC currently withholds from Spotlight.
    private(set) var blockedFolders: [String] = []
    private var requestedFolderAccess = false
    /// Set to false in automated tests so macOS never pops interactive TCC folder dialogs.
    var allowFolderAccessPrompts: Bool
    var needsFolderAccessCheck: Bool { allowFolderAccessPrompts && !requestedFolderAccess }
    var changed: () -> Void = {}
    private let make: @Sendable (String) -> Job
    private let makeOpened: @Sendable () -> Job
    /// Files that have been opened on this Mac, the latest first. They are few and answer every letter at once.
    private var opened: [String] = []
    private var task: Task<Void, Never>?
    private var text = ""

    init(
        make: @escaping @Sendable (String) -> Job = { FileSearch.spotlight($0) },
        opened: @escaping @Sendable () -> Job = { FileSearch.openedFiles() },
        allowFolderAccessPrompts: Bool = (DynoFolders.override == nil)
    ) {
        self.make = make
        makeOpened = opened
        self.allowFolderAccessPrompts = allowFolderAccessPrompts
    }

    /// Probes Downloads, Documents, and Desktop so macOS shows its one-time Files & Folders permission prompt
    /// (without this, macOS Spotlight silently strips Downloads/Documents/Desktop from kMDQueryScopeHome).
    func ensureFolderAccess(force: Bool = false) async -> Bool {
        guard allowFolderAccessPrompts else { return false }
        if !force && requestedFolderAccess { return false }
        requestedFolderAccess = true
        let previouslyBlocked = blockedFolders
        let denied = await Task.detached(priority: .userInitiated) {
            Self.probeProtectedFolders()
        }.value
        blockedFolders = denied
        let unlockedMore = denied.count < previouslyBlocked.count || previouslyBlocked.isEmpty && denied.isEmpty
        if unlockedMore, !text.isEmpty {
            let current = text
            text = ""
            search(current)
        }
        changed()
        return denied.isEmpty
    }

    nonisolated private static func probeProtectedFolders() -> [String] {
        let home = NSHomeDirectory()
        var denied: [String] = []
        for folder in SmartFileQuery.Folder.allCases {
            let path = folder.path(home: home)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: path)
            } catch {
                denied.append(folder.label)
            }
        }
        return denied
    }

    func prepare() {
        Task { [weak self, makeOpened] in
            let found = await Task.detached(priority: .userInitiated) { makeOpened().run() }.value
            guard let self, found != opened else { return }
            opened = found
            guard !text.isEmpty else { return }
            let parsed = SmartFileQuery.parse(text)
            guard !parsed.hasFilters else { return }
            paths = FileMatches.ranked(opened + paths, for: text)
            changed()
        }
    }
    func search(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != self.text else { return }
        let known = opened + paths
        cancel()
        self.text = text
        guard !text.isEmpty else { return }
        let parsed = SmartFileQuery.parse(text)
        if !parsed.hasFilters {
            paths = FileMatches.ranked(known, for: text)
            guard text.count >= Self.enough else { return }
        }
        isSearching = true
        let earlier = task
        task = Task { [weak self, make] in
            // Typing has to rest first. Short plain names are usually still being typed.
            let delayMs = parsed.hasFilters ? 140 : (text.count == Self.enough ? 220 : 130)
            try? await Task.sleep(for: .milliseconds(delayMs))
            // The earlier search has been stopped. Waiting for its end keeps it to one at a time.
            await earlier?.value
            if Task.isCancelled { return }
            let job = make(text)
            let found = await withTaskCancellationHandler { await Task.detached(priority: .userInitiated, operation: job.run).value } onCancel: { job.stop() }
            guard let self, !Task.isCancelled else { return }
            if parsed.hasFilters {
                paths = parsed.nameWords.isEmpty ? Array(found.prefix(120)) : FileMatches.ranked(found, for: parsed.nameWords.joined(separator: " "))
            } else {
                paths = FileMatches.ranked(opened + found, for: text)
            }
            isSearching = false
            changed()
        }
    }
    func cancel() {
        task?.cancel()
        text = ""
        isSearching = false
        paths = []
    }
    /// The file is no longer where it was.
    func forget(_ path: String) {
        opened.removeAll { $0 == path }
        paths.removeAll { $0 == path }
    }

    /// Combines plain-English filters (kind, folder, date, size) with fast Spotlight filename matching.
    nonisolated static func spotlight(_ text: String) -> Job {
        let parsed = SmartFileQuery.parse(text)
        let filterClauses = parsed.filterPredicates()
        let words = parsed.nameWords.prefix(6).map { escaped(Substring($0)) }
        let homeScope: Any = kMDQueryScopeHome as CFString
        let scopes: [Any] = parsed.folder.map { [$0.path()] } ?? [homeScope]

        if words.isEmpty && !filterClauses.isEmpty {
            return ask(filterClauses.joined(separator: " && "), newest: kMDItemFSContentChangeDate, scopes: scopes)
        }
        if words.isEmpty && parsed.folder != nil {
            return ask("kMDItemContentTypeTree == 'public.item'", newest: kMDItemFSContentChangeDate, scopes: scopes)
        }

        func combined(_ nameCondition: (String) -> String) -> Job {
            let clauses = filterClauses + words.map(nameCondition)
            return ask(clauses.joined(separator: " && "), newest: kMDItemFSContentChangeDate, scopes: scopes)
        }
        let beginning = combined { "kMDItemFSName == \"\($0)*\"cdw" }
        let inside = combined { $0.count > enough ? "kMDItemFSName == \"*\($0)*\"cd" : "kMDItemFSName == \"\($0)*\"cdw" }
        return Job(run: {
            let found = beginning.run()
            return found.count >= 80 || !words.contains { $0.count > enough } ? found : found + inside.run()
        }, stop: { beginning.stop(); inside.stop() })
    }
    nonisolated static func openedFiles() -> Job { ask("kMDItemLastUsedDate >= $time.iso(1990-01-01T00:00:00Z)", newest: kMDItemLastUsedDate, scopes: [kMDQueryScopeHome as CFString]) }

    nonisolated private static func ask(_ condition: String, newest date: CFString, scopes: [Any]) -> Job {
        guard let query = MDQueryCreate(nil, condition as CFString, nil, [date] as CFArray) else { return Job(run: { [] }, stop: {}) }
        MDQuerySetSearchScope(query, scopes as CFArray, 0)
        MDQuerySetSortOptionFlagsForAttribute(query, date, UInt32(kMDQueryReverseSortOrderFlag.rawValue))
        MDQuerySetMaxCount(query, 10_000)
        let stopped = StopMark()
        return Job(run: {
            guard !stopped.isSet, MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
            var found: [String] = []
            for index in 0..<MDQueryGetResultCount(query) where !stopped.isSet {
                guard let result = MDQueryGetResultAtIndex(query, index),
                      let path = MDItemCopyAttribute(Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue(), kMDItemPath) as? String,
                      FileMatches.isOffered(path, home: NSHomeDirectory()) else { continue }
                found.append(path)
            }
            return stopped.isSet ? [] : found
        }, stop: { stopped.set(); MDQueryStop(query) })
    }
    private final class StopMark: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }
    nonisolated private static func escaped(_ word: Substring) -> String {
        word.map { "\\\"*?'".contains($0) ? "\\\($0)" : String($0) }.joined()
    }
}
