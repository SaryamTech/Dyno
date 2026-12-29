import AppKit
import CryptoKit
import DynoCore
import Foundation

/// An extension as read from disk. All code is held in memory, so what runs is exactly what the digest covers.
struct ExtensionPackage: Sendable {
    var folder: URL
    var manifest: ExtensionManifest
    var files: [String: String]
    var digest: String

    static func read(_ folder: URL) throws -> ExtensionPackage {
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        guard let data = try? Data(contentsOf: root.appendingPathComponent("package.json")) else { throw ExtensionManifest.Problem.unreadable }
        let manifest = try ExtensionManifest(data: data)
        var files: [String: String] = [:], total = 0
        let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey], options: [.skipsHiddenFiles])
        while let file = walker?.nextObject() as? URL {
            if ["node_modules", "src"].contains(file.lastPathComponent) { walker?.skipDescendants(); continue }
            // Links are left out: they could lead outside the folder.
            guard ["js", "cjs", "json"].contains(file.pathExtension), (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, let source = try? String(contentsOf: file, encoding: .utf8) else { continue }
            total += source.utf8.count
            guard total < 40_000_000, files.count < 2000 else { throw DynoError("The extension is too large.") }
            files[String(file.standardizedFileURL.path.dropFirst(root.path.count + 1))] = source
        }
        var hash = SHA256()
        for (path, source) in files.sorted(by: { $0.key < $1.key }) { hash.update(data: Data("\(path)\u{0}\(source.utf8.count)\u{0}".utf8)); hash.update(data: Data(source.utf8)) }
        return ExtensionPackage(folder: root, manifest: manifest, files: files, digest: hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
    /// Where the built code of a command is. Source code in TypeScript has to be built first.
    func code(for command: String) -> String? { ["\(command).js", "dist/\(command).js", "build/\(command).js", "\(command).cjs"].first { files[$0] != nil } }
    func resolve(_ path: String) -> String? { [path, path + ".js", path + ".cjs", path + ".json", path + "/index.js"].first { files[$0] != nil } }
    func asset(_ name: String) -> URL? {
        let file = folder.appendingPathComponent("assets").appendingPathComponent(name).standardizedFileURL
        return file.path.hasPrefix(folder.path + "/assets/") && FileManager.default.fileExists(atPath: file.path) ? file : nil
    }
}

/// The extensions the user added. An extension runs only while its code is the code the user agreed to.
@MainActor final class ExtensionLibrary {
    enum Status { case ready(ExtensionPackage), changed(ExtensionPackage), broken(String) }
    private(set) var status: [String: Status] = [:]
    var changed: () -> Void = {}
    weak var services: LauncherServices?
    private var loadedGrants: [ExtensionGrant] = []

    func load(_ grants: [ExtensionGrant]) {
        guard grants != loadedGrants else { return }
        loadedGrants = grants
        if grants.isEmpty { status = [:]; changed(); return }
        Task {
            var found: [String: Status] = [:]
            for grant in grants { found[grant.folder] = await Task.detached(priority: .utility) { Self.check(grant) }.value }
            guard grants == loadedGrants else { return }
            status = found
            changed()
        }
    }
    func recheck() { let grants = loadedGrants; loadedGrants = []; load(grants) }
    nonisolated static func check(_ grant: ExtensionGrant) -> Status {
        do {
            let package = try ExtensionPackage.read(URL(fileURLWithPath: grant.folder))
            return package.digest == grant.digest ? .ready(package) : .changed(package)
        } catch { return .broken(error.localizedDescription) }
    }

    func entries(_ services: LauncherServices) -> [CatalogEntry] {
        services.preferences.extensions.flatMap { grant -> [CatalogEntry] in
            guard case .ready(let package) = status[grant.folder] else { return [] }
            return package.manifest.commands.map { command in
                services.command("extension:\(package.manifest.name):\(command.name)", command.title, icon(package), kind: package.manifest.title, subtitle: command.summary, keywords: [package.manifest.title]) {
                    [LauncherAction(command.showsPage ? "Open" : "Run", "puzzlepiece.extension", after: .stay) { [weak self] in try self?.open(command, of: package, grant) },
                     LauncherAction("Extension settings…", "gearshape", after: .stay) { services.openSettings(.extensions) }]
                }
            }
        }
    }
    private func icon(_ package: ExtensionPackage) -> LauncherIcon { package.asset(package.manifest.icon).map { .picture($0) } ?? .symbol("puzzlepiece.extension") }

    private func open(_ command: ExtensionManifest.Command, of package: ExtensionPackage, _ grant: ExtensionGrant) throws {
        guard let services else { return }
        guard package.code(for: command.name) != nil else { throw DynoError("“\(command.name).js” is missing. Build the extension first; Dyno runs the built JavaScript, not TypeScript.") }
        let settings = package.manifest.settings + command.settings
        let values = self.values(settings, package, grant)
        if settings.contains(where: { $0.required && (values[$0.name] ?? "").isEmpty }) {
            editSettings(package, grant, note: "This extension needs a few values before it can run.")
            return
        }
        let start: ([String: String]) -> Void = { arguments in ExtensionSession.start(command, of: package, settings: Self.typed(settings, values), arguments: arguments, services: services) }
        guard !command.arguments.isEmpty else { start([:]); return }
        services.model.push(command.title, form: FormModel(command.arguments.map { FormField(id: $0.name, kind: $0.secret ? .secret : .line, label: $0.placeholder, help: $0.required ? "" : "Optional") }, button: "Continue") { values in
            if let missing = command.arguments.first(where: { $0.required && (values[$0.name] ?? "").isEmpty }) { throw DynoError("Fill in “\(missing.placeholder)”.") }
            services.model.pop()
            start(values)
        })
    }

    // MARK: Settings of an extension

    private static func account(_ package: ExtensionPackage, _ setting: String) -> String { "extension:\(package.manifest.name):\(setting)" }
    private func values(_ settings: [ExtensionManifest.Setting], _ package: ExtensionPackage, _ grant: ExtensionGrant) -> [String: String] {
        Dictionary(settings.map { setting in (setting.name, setting.kind == .password ? KeyStore.read(Self.account(package, setting.name)) : grant.settings[setting.name] ?? setting.fallback) }) { first, _ in first }
    }
    private static func typed(_ settings: [ExtensionManifest.Setting], _ values: [String: String]) -> [String: Any] {
        Dictionary(settings.map { setting -> (String, Any) in
            let value = values[setting.name] ?? ""
            return (setting.name, setting.kind == .checkbox ? value == "true" : value)
        }) { first, _ in first }
    }
    func editSettings(_ package: ExtensionPackage, _ grant: ExtensionGrant, note: String = "") {
        guard let services else { return }
        var settings = package.manifest.settings
        for command in package.manifest.commands { settings += command.settings.filter { new in !settings.contains { $0.name == new.name } } }
        let values = values(settings, package, grant)
        var fields = settings.map { setting in
            let kind: FormField.Kind
            switch setting.kind {
            case .textfield: kind = .line
            case .password: kind = .secret
            case .checkbox: kind = .toggle
            case .dropdown: kind = .choice(setting.choices.map { ($0.title, $0.value) })
            }
            return FormField(id: setting.name, kind: kind, label: setting.title, value: values[setting.name] ?? "", help: setting.summary)
        }
        if !note.isEmpty { fields.insert(FormField(id: "note", kind: .note, label: note), at: 0) }
        services.model.push(package.manifest.title, form: FormModel(fields, button: "Save") { values in
            if let missing = settings.first(where: { $0.required && (values[$0.name] ?? "").isEmpty }) { throw DynoError("“\(missing.title)” is needed.") }
            var plain: [String: String] = [:]
            for setting in settings { if setting.kind == .password { try KeyStore.write(values[setting.name] ?? "", Self.account(package, setting.name)) } else { plain[setting.name] = values[setting.name] } }
            if let index = services.preferences.extensions.firstIndex(where: { $0.folder == grant.folder }) { services.preferences.extensions[index].settings = plain }
            services.model.pop()
        })
    }

    /// Asks before any code of the extension is run, with the facts that matter for the decision.
    func askForTrust(_ package: ExtensionPackage, update: Bool) {
        guard let services else { return }
        let manifest = package.manifest
        let commands = manifest.commands.map(\.title).joined(separator: ", ")
        let skipped = manifest.skipped.isEmpty ? "" : " Left out: \(manifest.skipped.joined(separator: "; "))."
        services.model.perform(LauncherAction("Trust", "checkmark.shield", confirmation: .init(
            title: update ? "“\(manifest.title)” has changed. Trust the new code?" : "Trust “\(manifest.title)”\(manifest.author.isEmpty ? "" : " by \(manifest.author)")?",
            detail: "It adds: \(commands).\(skipped) Its code can use the internet, the clipboard, the selected text and the names of your apps, and show pages in the launcher. It cannot read files or run programs. Dyno has not checked it.", button: "Trust and add", destructive: false), after: .stay) {
            let path = package.folder.path
            let old = services.preferences.extensions.first { $0.folder == path }
            services.preferences.extensions.removeAll { $0.folder == path }
            services.preferences.extensions.append(ExtensionGrant(folder: path, digest: package.digest, settings: old?.settings ?? [:]))
            services.model.report("“\(manifest.title)” is ready.")
        })
    }
    func remove(_ grant: ExtensionGrant) {
        guard let services else { return }
        if case .ready(let package)? = status[grant.folder] {
            for setting in package.manifest.settings + package.manifest.commands.flatMap(\.settings) where setting.kind == .password { try? KeyStore.write("", Self.account(package, setting.name)) }
            try? FileManager.default.removeItem(at: ExtensionStorage.folder(package.manifest.name))
        }
        services.preferences.extensions.removeAll { $0.folder == grant.folder }
    }
}
