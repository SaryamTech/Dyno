import AppKit
import Foundation
import DynoCore

typealias YouTubeState = BrowserMediaTrack

/// Tracks macOS System Now Playing automatically via the bundled MediaRemote adapter.
@MainActor final class MediaService: ObservableObject {
    @Published var connected = true
    @Published var track: YouTubeState?
    @Published var error: String?
    @Published var busy = false
    @Published var sourceName = "System Now Playing"
    private var systemSnapshot: SystemMediaSnapshot?
    private var refreshing = false
    private var revision = 0
    private var stream: SystemMediaStream?
    private var streamRetry = Date.distantPast
    private let loadSystemSnapshot: () async throws -> SystemMediaSnapshot?
    private let sendSystemCommand: (String, Double?) async throws -> Void

    init(
        loadSystemSnapshot: @escaping () async throws -> SystemMediaSnapshot? = { try await SystemMediaAdapter.snapshot() },
        sendSystemCommand: @escaping (String, Double?) async throws -> Void = { action, position in try await SystemMediaAdapter.command(action, position: position) }
    ) {
        self.loadSystemSnapshot = loadSystemSnapshot
        self.sendSystemCommand = sendSystemCommand
    }

    func connect() async {
        revision += 1
        connected = true
        await refresh()
    }

    func disconnect() {
        stopListening()
        revision += 1
        connected = false
        track = nil
        error = nil
        systemSnapshot = nil
    }

    /// Called once a second while open or counting. The system stream pushes updates on its own.
    func keepCurrent(at date: Date, visible: Bool) {
        guard connected else { return }
        if stream == nil, date >= streamRetry { listen(at: date) }
        if visible { advance(to: date) }
    }

    /// Advances playback position locally from the last report without re-querying the adapter.
    func advance(to date: Date) {
        guard let systemSnapshot else { return }
        publish(systemSnapshot, at: date)
    }

    private func listen(at date: Date) {
        streamRetry = date.addingTimeInterval(30)
        do {
            stream = try SystemMediaStream { [weak self] snapshot in
                guard let self, self.connected, !self.busy else { return }
                self.revision += 1
                self.publish(snapshot, at: Date())
            } ended: { [weak self] in
                self?.stream = nil
            }
        } catch { self.error = error.localizedDescription }
    }

    private func stopListening() {
        stream?.stop()
        stream = nil
        streamRetry = .distantPast
    }

    private func publish(_ snapshot: SystemMediaSnapshot?, at date: Date?) {
        if snapshot?.applicationIdentifier != systemSnapshot?.applicationIdentifier || systemSnapshot == nil {
            let name = snapshot?.applicationIdentifier.flatMap { identifier in
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)?.deletingPathExtension().lastPathComponent
            } ?? "System Now Playing"
            if sourceName != name { sourceName = name }
        }
        systemSnapshot = snapshot
        let updated = snapshot?.track(sourceName: sourceName, at: date)
        if track != updated { track = updated }
        if error != nil { error = nil }
    }

    func refresh() async {
        guard connected, !busy, !refreshing else { return }
        refreshing = true
        let requestedRevision = revision
        defer {
            refreshing = false
            if connected, !busy, revision != requestedRevision {
                Task { await self.refresh() }
            }
        }
        do {
            let snapshot = try await loadSystemSnapshot()
            guard connected, revision == requestedRevision else { return }
            publish(snapshot, at: nil)
        } catch {
            guard connected, revision == requestedRevision else { return }
            track = nil
            self.error = error.localizedDescription
        }
    }

    func command(_ action: String, position: Double? = nil) async {
        guard connected, !busy else { return }
        revision += 1
        busy = true
        do {
            guard let current = try await loadSystemSnapshot(), current.identity == systemSnapshot?.identity else {
                throw MediaError.message("The active media changed. Wait for the player to refresh and try again.")
            }
            guard connected else { busy = false; return }
            if action == "back" {
                guard let currentTrack = current.track(sourceName: sourceName), currentTrack.duration != nil else {
                    throw MediaError.message("Rewinding is unavailable for this stream.")
                }
                try await sendSystemCommand("seek", max(0, currentTrack.position - 10))
            } else {
                if action == "seek" {
                    guard current.duration.map({ $0.isFinite && $0 > 0 }) == true, position?.isFinite == true else {
                        throw MediaError.message("Seeking is unavailable for this stream.")
                    }
                }
                let target = position.map { min(current.duration ?? $0, max(0, $0)) }
                try await sendSystemCommand(action, target)
            }
            error = nil
        } catch { self.error = error.localizedDescription }
        busy = false
        if error == nil { await refresh() }
    }
}
