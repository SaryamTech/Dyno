import AppKit

/// The two slow calls of NSWorkspace, as async functions that report their errors.
enum Workspace {
    static func openApp(_ url: URL, activates: Bool = true) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in if let error { done.resume(throwing: error) } else { done.resume() } }
        }
    }
    /// Moves files to the Trash.
    static func recycle(_ urls: [URL]) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.recycle(urls) { _, error in if let error { done.resume(throwing: error) } else { done.resume() } }
        }
    }
}
