import CryptoKit
import DynoCore
import SwiftUI

struct ScriptFile: Sendable { var path: String; var command: ScriptCommand; var digest: String }

/// Script commands from the folder the user chose. Nothing runs before the user has agreed to that exact file.
@MainActor final class ScriptLibrary {
    private(set) var files: [ScriptFile] = []
    var changed: () -> Void = {}
    private var folder: String?

    func load(folder: String?) { self.folder = folder; refresh() }
    func refresh() {
        guard let folder else { if !files.isEmpty { files = []; changed() }; return }
        Task {
            let found = await Task.detached(priority: .utility) { Self.scan(folder) }.value
            guard folder == self.folder, found.map(\.digest) != files.map(\.digest) || found.map(\.path) != files.map(\.path) else { return }
            files = found
            changed()
        }
    }
    nonisolated static func scan(_ folder: String) -> [ScriptFile] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { !$0.hasPrefix(".") }.sorted().prefix(500).compactMap { read(folder + "/" + $0) }
    }
    nonisolated static func read(_ path: String) -> ScriptFile? {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int, size < 500_000, let data = try? Data(contentsOf: URL(fileURLWithPath: path)), let source = String(data: data, encoding: .utf8),
              let command = ScriptCommand(source: source) else { return nil }
        return ScriptFile(path: path, command: command, digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    func entries(_ services: LauncherServices) -> [CatalogEntry] { files.map { entry(for: $0, services) } }
    private func entry(for file: ScriptFile, _ services: LauncherServices) -> CatalogEntry {
        let script = file.command, name = (file.path as NSString).lastPathComponent, confirmation = confirmation(for: file, services)
        var takesText: (@MainActor (String) -> LauncherAction)?
        if script.arguments.count == 1 {
            takesText = { text in LauncherAction("Run", "terminal", confirmation: confirmation, after: script.output == .page ? .stay : .close) { try await self.run(file, [text], services) } }
        }
        let icon: LauncherIcon = script.icon.count == 1 ? .text(script.icon) : .symbol("terminal")
        return services.command("script:\(file.path)", script.title, icon, kind: "Script", subtitle: script.summary.isEmpty ? script.group : script.summary, keywords: [script.group, name], takesText: takesText) {
            [
                LauncherAction("Run", "terminal", confirmation: confirmation, after: !script.arguments.isEmpty || script.output == .page ? .stay : .close) {
                    if script.arguments.isEmpty { try await self.run(file, [], services) } else { self.askForArguments(of: file, services) }
                },
                LauncherAction("Open in editor", "pencil", shortcut: .command(Key.e)) { NSWorkspace.shared.open(URL(fileURLWithPath: file.path)) },
                LauncherAction("Show in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.path)]) }
            ]
        }
    }
    private func confirmation(for file: ScriptFile, _ services: LauncherServices) -> LauncherAction.Confirmation? {
        let title = "Run “\(file.command.title)”?", name = (file.path as NSString).lastPathComponent
        if services.preferences.approvedScripts[file.path] != file.digest {
            return .init(title: title, detail: "\(name) can do anything you can do on this Mac. Run it only if you know what it does. Dyno asks again when the file changes.", button: "Trust and run", destructive: false)
        }
        return file.command.needsConfirmation ? .init(title: title, detail: "This script asks to be confirmed each time.", button: "Run", destructive: false) : nil
    }
    private func askForArguments(of file: ScriptFile, _ services: LauncherServices) {
        let script = file.command, arguments = script.arguments
        let fields = arguments.enumerated().map { FormField(id: "\($0.offset)", kind: $0.element.secret ? .secret : .line, label: $0.element.placeholder, help: $0.element.optional ? "Optional" : "") }
        services.model.push(script.title, form: FormModel(fields, button: "Run") { values in
            let texts = arguments.indices.map { values["\($0)"] ?? "" }
            if let missing = arguments.indices.first(where: { !arguments[$0].optional && texts[$0].isEmpty }) { throw DynoError("Fill in “\(arguments[missing].placeholder)”.") }
            if script.output != .page { services.model.hide() }
            Task { do { try await self.run(file, texts, services) } catch { services.model.report(error.localizedDescription) } }
        })
    }

    private func run(_ file: ScriptFile, _ arguments: [String], _ services: LauncherServices) async throws {
        // The file may have changed since the user looked at it.
        guard Self.read(file.path)?.digest == file.digest else { refresh(); throw DynoError("The script has changed. Run it again to confirm the new version.") }
        if services.preferences.approvedScripts[file.path] != file.digest { services.preferences.approvedScripts[file.path] = file.digest }
        let script = file.command
        let values = zip(arguments, script.arguments).map { $1.percentEncoded ? $0.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? $0 : $0 }
        let place = URL(fileURLWithPath: file.path).deletingLastPathComponent()
        let folder = script.folder.map { $0.hasPrefix("/") || $0.hasPrefix("~") ? URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) : place.appendingPathComponent($0) } ?? place
        var command = [file.path]
        if !FileManager.default.isExecutableFile(atPath: file.path) {
            guard !script.interpreter.isEmpty else { throw DynoError("The script is not executable and does not name its interpreter in the first line.") }
            command = script.interpreter + command
        }
        let page = script.output == .page ? ScriptPage() : nil
        if let page { services.model.push(script.title, view: ScriptPageView(page: page, services: services)) }
        do {
            let path = "/opt/homebrew/bin:/usr/local/bin:" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
            let result = try await ProcessRunner.run(command[0], Array(command.dropFirst()) + values, folder: folder, environment: ["PATH": path], timeout: 300)
            let text = ScriptCommand.plain(result.output)
            if let page {
                page.text = text.isEmpty && result.status == 0 ? "The script printed nothing." : text + (result.errors.isEmpty ? "" : "\n" + ScriptCommand.plain(result.errors))
                page.status = result.status == 0 ? "Finished" : "Ended with error \(result.status)"
            } else if result.status != 0 { throw DynoError("\(script.title) failed: \(ScriptCommand.lastLine(of: result.errors.isEmpty ? result.output : result.errors))") }
            else if script.output == .lastLine { services.model.report(ScriptCommand.lastLine(of: result.output).isEmpty ? "\(script.title) finished." : ScriptCommand.lastLine(of: result.output)) }
        } catch {
            if let page { page.text = error.localizedDescription; page.status = "Could not run" } else { throw error }
        }
    }
}

@MainActor final class ScriptPage: ObservableObject { @Published var text = ""; @Published var status: String? }

private struct ScriptPageView: View {
    @ObservedObject var page: ScriptPage
    let services: LauncherServices
    var body: some View {
        VStack(spacing: 0) {
            ScrollView { Text(page.text).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
            HStack {
                if let status = page.status { Text(status).foregroundStyle(DynoPalette.secondary) } else { ProgressView().controlSize(.small); Text("Running").foregroundStyle(DynoPalette.secondary) }
                Spacer()
                Button("Copy output") { services.output.copy(page.text); services.model.report("Copied.") }.disabled(page.status == nil).keyboardShortcut("c", modifiers: [.command, .shift])
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }
    }
}
