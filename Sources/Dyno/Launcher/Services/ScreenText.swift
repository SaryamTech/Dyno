import AppKit
import DynoCore
import Vision

/// Reads text in pictures with Apple's Vision framework, on this Mac.
enum ScreenText {
    static func read(_ file: URL) async throws -> String {
        try await Task.detached(priority: .utility) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(url: file).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
    /// Lets the user drag over a part of the screen and copies the text in it. The picture is deleted at once.
    @MainActor static func captureArea(_ services: LauncherServices) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dyno-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try await ProcessRunner.run("/usr/sbin/screencapture", ["-i", "-x", file.path], timeout: 120)
        // No file means the user pressed Escape, or macOS has not allowed screen recording.
        guard FileManager.default.fileExists(atPath: file.path) else {
            guard CGPreflightScreenCaptureAccess() else { throw DynoError("Allow Dyno under Privacy & Security → Screen & System Audio Recording, then try again.") }
            return
        }
        let text = try await read(file)
        guard !text.isEmpty else { throw DynoError("No text found in this area.") }
        services.output.copy(text)
        services.controller.show(notice: "Copied: \(text.prefix(80))")
    }
}

/// Recognised text of the pictures in the screenshot folder, so they can be searched.
@MainActor final class ScreenshotIndex {
    struct Entry: Codable { var changed: Date; var text: String }
    static let shared = ScreenshotIndex()
    private(set) var entries: [String: Entry] = [:]
    private(set) var remaining = 0
    private let file = DynoFolders.support.appendingPathComponent("Launcher/screenshots.json")
    private var task: Task<Void, Never>?
    private init() { if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([String: Entry].self, from: data) { entries = saved } }

    static var systemFolder: String { ((UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") ?? "~/Desktop") as NSString).expandingTildeInPath }

    /// Reads new pictures while the page is open. Pictures that are gone are dropped.
    func update(folder: String, progress: @escaping () -> Void) {
        task?.cancel()
        task = Task {
            let found = await Task.detached(priority: .utility) { Self.pictures(folder) }.value
            entries = entries.filter { found[$0.key] != nil }
            let missing = found.filter { entries[$0.key]?.changed != $0.value }.sorted { $0.value > $1.value }
            remaining = missing.count
            progress()
            for (path, changed) in missing {
                if Task.isCancelled { break }
                entries[path] = Entry(changed: changed, text: (try? await ScreenText.read(URL(fileURLWithPath: path))) ?? "")
                remaining -= 1
                if remaining % 5 == 0 { progress() }
            }
            if !missing.isEmpty { save() }
            remaining = 0
            progress()
        }
    }
    func stop() { task?.cancel() }
    func clear() { stop(); entries = [:]; try? FileManager.default.removeItem(at: file) }
    private func save() { if let data = try? JSONEncoder().encode(entries) { try? DynoFolders.writePrivate(data, to: file) } }
    nonisolated private static func pictures(_ folder: String) -> [String: Date] {
        let url = URL(fileURLWithPath: folder)
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
        let pictures = files.filter { ["png", "jpg", "jpeg", "heic", "tiff"].contains($0.pathExtension.lowercased()) }.map { ($0.path, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        return Dictionary(pictures.sorted { $0.1 > $1.1 }.prefix(1000).map { $0 }) { first, _ in first }
    }
}

@MainActor final class ScreenshotSource: LauncherSource {
    private unowned let services: LauncherServices
    private let index = ScreenshotIndex.shared
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { index.remaining > 0 ? "Reading \(index.remaining) pictures…" : "Search text in screenshots" }
    var showsDetail: Bool { true }
    var isLoading: Bool { index.remaining > 0 }
    func activate() { if let folder = services.preferences.screenshotsFolder { index.update(folder: folder) { [weak self] in self?.changed?() } } }
    func deactivate() { index.stop() }

    func sections(for query: String) -> [LauncherSection] {
        guard services.preferences.screenshotsFolder != nil else { return [] }
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let found = index.entries.filter { entry in words.allSatisfy { entry.value.text.localizedCaseInsensitiveContains($0) || (entry.key as NSString).lastPathComponent.localizedCaseInsensitiveContains($0) } }.sorted { $0.value.changed > $1.value.changed }.prefix(100)
        return [LauncherSection(title: "Screenshots", items: found.map { path, entry in
            var item = FilesSource.item(path, services)
            let line = entry.text.split(separator: "\n").first { line in words.contains { line.localizedCaseInsensitiveContains($0) } }
            item.subtitle = line.map(String.init) ?? entry.changed.formatted(date: .abbreviated, time: .shortened)
            let actions = item.actions
            item.actions = { [services] in entry.text.isEmpty ? actions() : [LauncherAction("Copy text", "text.viewfinder") { services.output.copy(entry.text) }] + actions() }
            return item
        })]
    }
    func empty(for query: String) -> LauncherEmpty {
        if services.preferences.screenshotsFolder == nil {
            let folder = ScreenshotIndex.systemFolder
            return LauncherEmpty(symbol: "text.viewfinder", title: "Search the text in your screenshots", detail: "Dyno reads the pictures in \((folder as NSString).abbreviatingWithTildeInPath) on this Mac, while this page is open. Choose another folder in Launcher settings.", action: LauncherAction("Read this folder", "text.viewfinder", after: .reload) { [weak self] in self?.services.preferences.screenshotsFolder = folder; self?.activate() })
        }
        return LauncherEmpty(symbol: "text.viewfinder", title: isLoading ? "Reading your screenshots" : "Nothing found", detail: isLoading ? "\(index.remaining) pictures to go." : query.isEmpty ? "The folder has no pictures, or macOS does not let Dyno see it." : "No picture contains “\(query)”.")
    }
}
