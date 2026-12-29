import AppKit
import DynoCore
import UniformTypeIdentifiers

/// Keeps snippets, quicklinks, layouts, AI commands and command settings the same on several Macs through a folder the user already syncs.
/// Each Mac writes only the file with its own name, so two Macs never write the same file.
@MainActor final class SyncService: ObservableObject {
    enum State: Equatable { case never, working, done(Date, otherMacs: Int), failed(String) }
    @Published private(set) var state = State.never

    var summary: String {
        switch state {
        case .never: return "Not synced yet"
        case .working: return "Syncing…"
        case .done(let date, let others): return "Last synced \(date.formatted(date: .omitted, time: .shortened)), \(others) other \(others == 1 ? "Mac" : "Macs")"
        case .failed(let problem): return problem
        }
    }

    func run(_ library: Library, folder: URL, identity: String) async -> Library? {
        state = .working
        do {
            let (merged, others) = try await Task.detached(priority: .utility) { try Self.exchange(library, folder: folder, identity: identity) }.value
            state = .done(Date(), otherMacs: others)
            return merged
        } catch { state = .failed("The sync folder could not be used: \(error.localizedDescription)"); return nil }
    }
    nonisolated static func exchange(_ library: Library, folder: URL, identity: String) throws -> (Library, Int) {
        guard (try? folder.checkResourceIsReachable()) == true else { throw DynoError("The folder is missing.") }
        let own = "Dyno-\(identity).json"
        var others: [Library] = []
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasPrefix("Dyno-") && name.hasSuffix(".json") && name != own {
            let file = folder.appendingPathComponent(name)
            // A file that is still arriving cannot be read yet. It is picked up the next time.
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 20_000_000, let data = try? Data(contentsOf: file), let other = try? JSONDecoder().decode(Library.self, from: data) else { continue }
            others.append(other)
        }
        let merged = Library.merged([library] + others)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(merged), file = folder.appendingPathComponent(own)
        // Writing only real changes keeps the folder service quiet.
        if (try? Data(contentsOf: file)) != data { try data.write(to: file, options: .atomic) }
        return (merged, others.count)
    }
}

extension LauncherServices {
    func exportLibrary() {
        Task {
            await controller.whileHeldOpen {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.json]
                panel.nameFieldStringValue = "Dyno launcher.json"
                panel.message = "Snippets, quicklinks, layouts, AI commands and command settings. Clipboard history and API keys are not included."
                guard await panel.begin() == .OK, let url = panel.url else { return }
                do {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    try encoder.encode(library.library).write(to: url, options: .atomic)
                    model.report("Exported.")
                } catch { model.report("Could not export: \(error.localizedDescription)") }
            }
        }
    }
    func importLibrary() {
        Task {
            await controller.whileHeldOpen {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                panel.message = "Choose a file exported by Dyno. What you already have stays."
                guard await panel.begin() == .OK, let url = panel.url else { return }
                do {
                    let file = try JSONDecoder().decode(Library.self, from: Data(contentsOf: url))
                    let before = library.library.recordCount
                    library.edit { $0.add(file) }
                    model.report("Imported \(library.library.recordCount - before) new items.")
                } catch { model.report("This file could not be read as a Dyno export.") }
            }
        }
    }
    func chooseFolder(_ message: String) async -> String? {
        await controller.whileHeldOpen {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.message = message
            return await panel.begin() == .OK ? panel.url?.path : nil
        }
    }
}
