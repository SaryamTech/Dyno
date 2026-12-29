import AppKit
import DynoCore

/// Keeps Spotlight from answering to the launcher's shortcut while Dyno runs.
///
/// A small helper waits for Dyno to end and puts the shortcut back, so a crash or a forced quit cannot leave the keys dead.
/// Without that helper nothing is switched off.
@MainActor final class SpotlightQuiet {
    /// Starts the helper for this copy and returns how to stop it. `ended` is called if it ends by itself.
    typealias StartGuard = @MainActor (_ copy: RunningCopy, _ ended: @escaping @MainActor () -> Void) throws -> () -> Void

    private let claims: SpotlightClaims
    private let copy: RunningCopy
    private let startGuard: StartGuard
    private var stopGuard: (() -> Void)?
    private var shortcut: KeyCombination?
    private var observers: [NSObjectProtocol] = []
    /// A shortcut that should be off still answers.
    private(set) var failed = false

    init(claims: SpotlightClaims, copy: RunningCopy, startGuard: @escaping StartGuard) {
        self.claims = claims; self.copy = copy; self.startGuard = startGuard
        // macOS may switch the shortcut on again, or the user may change it in System Settings. Each of these is a moment to look; nothing is polled.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.check() } })
        }
    }
    /// Nothing if this macOS does not offer the calls.
    convenience init?() {
        guard let system = WindowServerHotkeys(), let copy = RunningCopy(process: getpid()) else { return nil }
        self.init(claims: SpotlightClaims(system: system), copy: copy, startGuard: Self.helper)
    }
    deinit { for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) } }

    func isSpotlight(_ combination: KeyCombination) -> Bool { !claims.matches(combination).isEmpty }
    func clashes(with combination: KeyCombination) -> Bool { !claims.clashes(with: combination).isEmpty }

    /// The launcher's shortcut as registered, or nothing when Spotlight may answer to all of its own.
    func apply(_ shortcut: KeyCombination?) { self.shortcut = shortcut; check() }
    func stop() { apply(nil) }

    func check() {
        let needs = claims.clashes(with: shortcut)
        do {
            if !needs.isEmpty, stopGuard == nil { try begin() }
            failed = try !claims.update(copy, needs: needs)
        } catch {
            failed = !needs.isEmpty
            _ = try? claims.update(copy, needs: [])
        }
        if needs.isEmpty { stopGuard?(); stopGuard = nil }
    }
    private func begin() throws {
        let start = Date()
        stopGuard = try startGuard(copy) { [weak self] in
            self?.stopGuard = nil
            // One that ends at once would only end again; the next occasion is soon enough.
            if Date().timeIntervalSince(start) > 5 { self?.check() }
        }
    }

    private static func helper(for copy: RunningCopy, ended: @escaping @MainActor () -> Void) throws -> () -> Void {
        let process = Process()
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/DynoShortcutGuard")
        process.arguments = [String(copy.process), String(copy.started)]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in Task { @MainActor in ended() } }
        try process.run()
        return { process.terminationHandler = nil; process.terminate() }
    }
}
