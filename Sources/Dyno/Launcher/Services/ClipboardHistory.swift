import AppKit
import CryptoKit
import DynoCore

/// What was copied, kept on this Mac only, in its own folder. It records nothing until the user turns it on.
/// Converting, hashing and all writing happen on one background queue, so entries stay in the order they were copied.
@MainActor final class ClipboardHistory: ObservableObject {
    @Published private(set) var timeline = ClipboardTimeline() { didSet { revision += 1 } }
    /// Goes up with every change, so that an answer about an older list is recognised.
    private(set) var revision = 0
    private let folder: URL
    private let board: NSPasteboard
    private let ownChange: () -> Int
    private var timer: Timer?
    private var seen = 0
    private var policy = ClipboardPolicy()
    private var saveTask: Task<Void, Never>?
    private var file: URL { folder.appendingPathComponent("history.json") }
    private let disk = DispatchQueue(label: "com.Saryam.Dyno.clipboard", qos: .utility)
    /// Goes up when everything is cleared. Work that began earlier is thrown away.
    private var generation = 0

    init(folder: URL = DynoFolders.support.appendingPathComponent("Clipboard", isDirectory: true), board: NSPasteboard = .general, ownChange: @escaping () -> Int = { 0 }) {
        self.folder = folder; self.board = board; self.ownChange = ownChange
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(ClipboardTimeline.self, from: data) {
            timeline = saved
            // Pictures are written before the list that names them. After a crash some may belong to no entry.
            let known = Set(saved.entries.map { "\($0.id.uuidString).png" }), images = folder.appendingPathComponent("Images")
            disk.async {
                for name in (try? FileManager.default.contentsOfDirectory(atPath: images.path)) ?? [] where !known.contains(name) { try? FileManager.default.removeItem(at: images.appendingPathComponent(name)) }
            }
        }
    }

    /// macOS can be told to keep the clipboard from an app. The property is newer than this SDK.
    var isBlockedByMacOS: Bool { board.responds(to: Selector(("accessBehavior"))) && (board.value(forKey: "accessBehavior") as? Int) == 3 }

    func apply(_ preferences: LauncherPreferences) {
        policy = preferences.clipboardPolicy
        let shouldRun = preferences.clipboardEnabled && !preferences.clipboardPaused
        if shouldRun, timer == nil {
            // What was copied before recording started is not recorded.
            seen = board.changeCount
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
            timer.tolerance = 0.2
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !shouldRun { timer?.invalidate(); timer = nil }
        prune()
    }

    /// Looks at the clipboard only when its counter has moved.
    func check(now: Date = Date()) {
        guard board.changeCount != seen else { return }
        seen = board.changeCount
        guard seen != ownChange(), let types = board.types?.map(\.rawValue) else { return }
        let app = NSWorkspace.shared.frontmostApplication
        // The marks are checked before any content is read.
        guard policy.accepts(types: types, bundle: app?.bundleIdentifier, bytes: 1) else { return }
        let source = app.flatMap { app in app.bundleIdentifier.map { ClipboardEntry.Source(bundle: $0, name: app.localizedName ?? $0) } }
        let policy = policy
        func keep(_ kind: ClipboardEntry.Kind?, _ text: String) {
            record { ClipboardEntry(kind: kind ?? ClipboardEntry.kind(ofText: text), text: text, digest: Self.digest(Data(text.utf8)), bytes: text.utf8.count, source: source, at: now) }
        }
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            keep(.files, files.map(\.path).joined(separator: "\n"))
        } else if let text = board.string(forType: .string), !text.isEmpty {
            guard text.utf8.count <= policy.maxBytes else { return }
            keep(nil, text)
        } else if let type = board.availableType(from: [.png, .tiff]), let data = board.data(forType: type) {
            guard type == .png ? data.count <= policy.maxBytes : policy.mayFit(uncompressedBytes: data.count) else { return }
            let images = folder.appendingPathComponent("Images", isDirectory: true)
            record {
                guard let png = type == .png ? data : NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]), !png.isEmpty, png.count <= policy.maxBytes else { return nil }
                let entry = ClipboardEntry(kind: .image, text: "", digest: Self.digest(png), bytes: png.count, source: source, at: now)
                return (try? DynoFolders.writePrivate(png, to: images.appendingPathComponent("\(entry.id.uuidString).png"))) == nil ? nil : entry
            }
        }
    }
    /// Prepares an entry in the background and adds it afterwards.
    private func record(_ prepare: @escaping @Sendable () -> ClipboardEntry?) {
        let generation = generation
        disk.async {
            guard let entry = autoreleasepool(invoking: prepare) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { if self.generation == generation { self.add(entry) } } }
        }
    }
    /// Returns once everything copied so far is in the history. For tests.
    func settled() async {
        await withCheckedContinuation { done in disk.async { DispatchQueue.main.async { done.resume() } } }
    }
    nonisolated private static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private func imageFile(_ id: UUID) -> URL { folder.appendingPathComponent("Images/\(id.uuidString).png") }

    /// Where the picture of an entry is stored.
    func pictureFile(_ entry: ClipboardEntry) -> URL? { entry.kind == .image ? imageFile(entry.id) : nil }

    private func add(_ entry: ClipboardEntry) {
        var fresh = timeline
        fresh.insert(entry)
        let dropped = fresh.prune(policy, now: Date())
        timeline = fresh
        // The same picture copied again keeps its first entry, so the new file is not needed.
        removeFiles(dropped + (fresh.entries.contains { $0.id == entry.id } ? [] : [entry]))
        saveSoon()
    }
    func prune(now: Date = Date()) {
        // Published state is only touched when something goes, because touching it redraws.
        var fresh = timeline
        let dropped = fresh.prune(policy, now: now)
        guard !dropped.isEmpty else { return }
        timeline = fresh
        removeFiles(dropped)
        saveSoon()
    }
    private func removeFiles(_ entries: [ClipboardEntry]) {
        let files = entries.compactMap(pictureFile)
        guard !files.isEmpty else { return }
        disk.async { for file in files { try? FileManager.default.removeItem(at: file) } }
    }
    func remove(_ id: UUID) { if let entry = timeline.remove(id) { removeFiles([entry]); save() } }
    func togglePin(_ id: UUID) { timeline.togglePin(id); save() }
    func clear() {
        generation += 1
        timeline.removeAll()
        PictureCache.shared.removeAll()
        saveTask?.cancel()
        disk.async { [folder] in try? FileManager.default.removeItem(at: folder) }
    }

    /// Puts an entry back on the clipboard.
    func copy(_ entry: ClipboardEntry) throws {
        board.clearContents()
        switch entry.kind {
        case .image:
            guard let data = try? Data(contentsOf: imageFile(entry.id)) else { throw DynoError("The picture is no longer available.") }
            board.setData(data, forType: .png)
        case .files:
            let files = entry.text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !files.isEmpty else { throw DynoError("The files have been moved or deleted.") }
            board.writeObjects(files as [NSURL])
        default: board.setString(entry.text, forType: .string)
        }
    }

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.save() }
        }
    }
    private func save() {
        saveTask?.cancel()
        let timeline = timeline, file = file
        disk.async {
            guard !timeline.entries.isEmpty || FileManager.default.fileExists(atPath: file.path) else { return }
            if let data = try? JSONEncoder().encode(timeline) { try? DynoFolders.writePrivate(data, to: file) }
        }
    }
    /// Writes the list and waits for it, before Dyno quits.
    func saveNow() {
        save()
        disk.sync {}
    }
}
