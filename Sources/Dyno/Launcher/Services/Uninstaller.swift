import AppKit
import DynoCore

/// Lists apps that can be removed.
@MainActor final class UninstallPicker: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Which app should go?" }
    func sections(for query: String) -> [LauncherSection] {
        let search = SearchQuery(query)
        let apps = services.apps.apps.filter { !Leftovers.isProtected(path: $0.path, bundle: $0.bundle, own: Bundle.main.bundleIdentifier) && (search.isEmpty || search.score($0.search).map { $0 > 0.4 } ?? false) }
        return [LauncherSection(title: "Apps", items: apps.map { app in
            LauncherItem(id: "remove:\(app.path)", icon: .file(app.path), title: app.name, subtitle: (app.path as NSString).deletingLastPathComponent) { [services] in
                [LauncherAction("Show what would be removed", "trash", after: .stay) { services.model.push("Uninstall \(app.name)", UninstallSource(app: app, services: services)) }]
            }
        })]
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "app.dashed", title: "Nothing found", detail: "Apps that belong to macOS are not listed.") }
}

/// One app with the files it left in the user's Library. Everything goes to the Trash, and only after a confirmation.
@MainActor final class UninstallSource: LauncherSource {
    struct Leftover: Sendable { var url: URL; var bytes: Int }
    private unowned let services: LauncherServices
    private let app: InstalledApp
    private var files: [Leftover] = []
    private var kept: Set<URL> = []
    private(set) var isLoading = true
    var changed: (() -> Void)?
    init(app: InstalledApp, services: LauncherServices) { self.app = app; self.services = services }
    var prompt: String { "Files of \(app.name)" }

    func activate() {
        guard files.isEmpty else { return }
        let app = app
        Task { files = await Task.detached(priority: .userInitiated) { Self.find(app) }.value; isLoading = false; changed?() }
    }
    nonisolated static func find(_ app: InstalledApp, library: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")) -> [Leftover] {
        let rules = Leftovers(bundle: app.bundle, name: app.name)
        var urls = [URL(fileURLWithPath: app.path)]
        for folder in Leftovers.folders {
            let place = library.appendingPathComponent(folder)
            urls += ((try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? []).filter { rules.includes($0, in: folder) }.sorted().map { place.appendingPathComponent($0) }
        }
        return urls.map { Leftover(url: $0, bytes: size($0)) }
    }
    nonisolated private static func size(_ url: URL) -> Int {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        guard values.isDirectory == true else { return values.totalFileAllocatedSize ?? 0 }
        var total = 0
        for case let file as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) ?? .init() { total += (try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0 }
        return total
    }

    func sections(for query: String) -> [LauncherSection] {
        let chosen = files.filter { !kept.contains($0.url) }
        guard !files.isEmpty else { return [] }
        let total = ByteText.storage(UInt64(chosen.reduce(0) { $0 + $1.bytes }))
        let remove = LauncherItem(id: "remove.all", icon: .symbol("trash"), title: "Move \(chosen.count) \(chosen.count == 1 ? "item" : "items") to the Trash", subtitle: total) { [weak self] in self.map { [$0.removal(chosen, total)] } ?? [] }
        let rows = files.filter { query.isEmpty || $0.url.path.localizedCaseInsensitiveContains(query) }.map { file in
            LauncherItem(id: "leftover:\(file.url.path)", icon: kept.contains(file.url) ? .symbol("circle") : .symbol("checkmark.circle.fill"), title: file.url.lastPathComponent, subtitle: (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath, kind: ByteText.storage(UInt64(file.bytes))) { [weak self] in
                [
                    LauncherAction(self?.kept.contains(file.url) == true ? "Remove this too" : "Keep this", "checkmark.circle", after: .reload) { if self?.kept.remove(file.url) == nil { self?.kept.insert(file.url) } },
                    LauncherAction("Show in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                ]
            }
        }
        return [LauncherSection(title: "Remove", items: chosen.isEmpty ? [] : [remove]), LauncherSection(title: "Return keeps or removes one", items: rows)]
    }
    private func removal(_ chosen: [Leftover], _ total: String) -> LauncherAction {
        LauncherAction("Move to Trash", "trash", confirmation: .init(title: "Uninstall \(app.name)?", detail: "\(app.name) is asked to quit, then \(chosen.count) items (\(total)) move to the Trash. You can put them back from there until you empty it.", button: "Move to Trash"), after: .stay) { [weak self] in
            guard let self else { return }
            for running in NSWorkspace.shared.runningApplications where running.bundleURL?.path == app.path { running.terminate() }
            for _ in 0..<20 where NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == self.app.path }) { try await Task.sleep(for: .milliseconds(250)) }
            guard !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == self.app.path }) else { throw DynoError("\(app.name) is still open. Quit it and try again.") }
            do { try await Workspace.recycle(chosen.map(\.url)) }
            catch { throw DynoError("Not everything could be moved: \(error.localizedDescription)") }
            services.apps.refresh(force: true)
            services.model.popAll()
            services.model.report("\(app.name) is in the Trash.")
        }
    }
    func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "magnifyingglass", title: isLoading ? "Looking for its files" : "Nothing found", detail: "") }
}
