import Foundation

/// Runs the first call at once and then at most one call per interval. The last call always runs.
@MainActor final class Throttle {
    private let interval: Duration
    private var waiting: (() -> Void)?
    private var pause: Task<Void, Never>?
    init(_ interval: Duration) { self.interval = interval }

    func callAsFunction(_ work: @escaping () -> Void) {
        guard pause == nil else { waiting = work; return }
        work()
        rest()
    }
    /// Runs a waiting call now.
    func flush() {
        pause?.cancel()
        pause = nil
        let work = waiting
        waiting = nil
        work?()
    }
    private func rest() {
        pause = Task { [weak self, interval] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled, let self else { return }
            self.pause = nil
            if let work = self.waiting { self.waiting = nil; work(); self.rest() }
        }
    }
}
