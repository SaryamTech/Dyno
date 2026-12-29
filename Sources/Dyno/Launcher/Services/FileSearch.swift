import CoreServices
import DynoCore
import Foundation

/// File names from the Spotlight index. Nothing is indexed by Dyno itself.
@MainActor final class FileSearch {
    /// One question to the index. `run` blocks until it is answered or stopped.
    struct Job: Sendable {
        var run: @Sendable () -> [String]
        var stop: @Sendable () -> Void
    }
    /// Shorter texts match a large part of the disk and keep Spotlight busy for seconds.
    nonisolated static let enough = 3
    private(set) var paths: [String] = []
    private(set) var isSearching = false
    var changed: () -> Void = {}
    private let make: @Sendable (String) -> Job
    private let makeOpened: @Sendable () -> Job
    /// Files that have been opened on this Mac, the latest first. They are few and answer every letter at once.
    private var opened: [String] = []
    private var task: Task<Void, Never>?
    private var text = ""

    init(make: @escaping @Sendable (String) -> Job = { FileSearch.spotlight($0) }, opened: @escaping @Sendable () -> Job = { FileSearch.openedFiles() }) {
        self.make = make
        makeOpened = opened
    }

    func prepare() {
        Task { [weak self, makeOpened] in
            let found = await Task.detached(priority: .userInitiated) { makeOpened().run() }.value
            guard let self, found != opened else { return }
            opened = found
            guard !text.isEmpty else { return }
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
        paths = FileMatches.ranked(known, for: text)
        guard text.count >= Self.enough else { return }
        isSearching = true
        let earlier = task
        task = Task { [weak self, make] in
            // Typing has to rest first. Three letters are usually still being typed.
            try? await Task.sleep(for: .milliseconds(text.count == Self.enough ? 220 : 130))
            // The earlier search has been stopped. Waiting for its end keeps it to one at a time.
            await earlier?.value
            if Task.isCancelled { return }
            let job = make(text)
            let found = await withTaskCancellationHandler { await Task.detached(priority: .userInitiated, operation: job.run).value } onCancel: { job.stop() }
            guard let self, !Task.isCancelled else { return }
            paths = FileMatches.ranked(opened + found, for: text)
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

    /// The newest files with these words in their names. Words are looked for where a word begins, which the index answers much faster; inside a word only when that finds little.
    nonisolated static func spotlight(_ text: String) -> Job {
        let words = text.split(whereSeparator: \.isWhitespace).prefix(6).map { escaped($0) }
        func named(_ condition: (String) -> String) -> Job { ask(words.map(condition).joined(separator: " && "), newest: kMDItemFSContentChangeDate) }
        // A single letter between other words matches nearly every name, so it is looked for at the start of a word as well.
        let beginning = named { "kMDItemFSName == \"\($0)*\"cdw" }
        let inside = named { $0.count > enough ? "kMDItemFSName == \"*\($0)*\"cd" : "kMDItemFSName == \"\($0)*\"cdw" }
        return Job(run: {
            let found = beginning.run()
            return found.count >= 80 || !words.contains { $0.count > enough } ? found : found + inside.run()
        }, stop: { beginning.stop(); inside.stop() })
    }
    nonisolated static func openedFiles() -> Job { ask("kMDItemLastUsedDate >= $time.iso(1990-01-01T00:00:00Z)", newest: kMDItemLastUsedDate) }

    /// The scope is the whole home folder. With single folders as the scope, macOS would ask for access to Documents, Desktop and Downloads; the index has no way to leave folders out.
    /// So the limit has to be high enough: with many installed packages, nearly all of the newest thousand files called “readme” are theirs.
    nonisolated private static func ask(_ condition: String, newest date: CFString) -> Job {
        guard let query = MDQueryCreate(nil, condition as CFString, nil, [date] as CFArray) else { return Job(run: { [] }, stop: {}) }
        MDQuerySetSearchScope(query, [kMDQueryScopeHome] as CFArray, 0)
        MDQuerySetSortOptionFlagsForAttribute(query, date, UInt32(kMDQueryReverseSortOrderFlag.rawValue))
        // Without a limit Spotlight collects every match before it answers.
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
    /// Characters with a meaning in a Spotlight query stand for themselves.
    nonisolated private static func escaped(_ word: Substring) -> String {
        word.map { "\\\"*?'".contains($0) ? "\\\($0)" : String($0) }.joined()
    }
}
