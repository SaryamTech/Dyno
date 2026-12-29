import Combine
import DynoCore
import Foundation

@MainActor final class MetadataFixture {
    var paused = false
    var shouldSuspend = false
    var pending: CheckedContinuation<SystemMediaSnapshot?, Never>?
    var commands = 0

    func snapshot() throws -> SystemMediaSnapshot {
        let data = Data("{\"title\":\"Test track\",\"artist\":\"Fixture\",\"playing\":\(!paused),\"processIdentifier\":123,\"elapsedTime\":12,\"duration\":120}".utf8)
        return try JSONDecoder().decode(SystemMediaSnapshot.self, from: data)
    }

    func load() async throws -> SystemMediaSnapshot? {
        if shouldSuspend {
            shouldSuspend = false
            return await withCheckedContinuation { pending = $0 }
        }
        return try snapshot()
    }

    func send(_ action: String, position: Double?) async throws {
        commands += 1
        if action == "toggle" { paused.toggle() }
    }

    func service() -> MediaService {
        MediaService(loadSystemSnapshot: { try await self.load() }, sendSystemCommand: { try await self.send($0, position: $1) })
    }
}

@main struct MediaServiceRegression {
    @MainActor static func main() async throws {
        try await backgroundRefreshDoesNotFlashControls()
        try await commandIsNotDroppedDuringPolling()
        try await staleRefreshCannotReconnectAfterDisconnect()
        try await redundantSnapshotDoesNotRepublishTrack()
        try await playbackMovesOnWithoutAskingAgain()
        try legacyPreferencesDefaultToRed()
        try customAccentPreferencesRoundTrip()
        try corruptAccentDoesNotResetOtherPreferences()
        try legalAcceptanceRoundTripsWithoutChangingLegacySettings()
        print("Executed 9 media service and appearance regression cases.")
    }

    @MainActor private static func expect(_ condition: Bool, _ message: String) throws {
        if !condition { throw MediaError.message(message) }
    }

    @MainActor private static func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        throw MediaError.message("Timed out waiting for the regression fixture.")
    }

    @MainActor private static func backgroundRefreshDoesNotFlashControls() async throws {
        let fixture = MetadataFixture()
        let media = fixture.service()
        await media.refresh()
        var busyChanges: [Bool] = []
        let subscription = media.$busy.sink { busyChanges.append($0) }
        fixture.shouldSuspend = true
        let refresh = Task { await media.refresh() }
        try await waitUntil { fixture.pending != nil }
        try expect(!media.busy, "Background polling disabled the controls.")
        fixture.pending?.resume(returning: try fixture.snapshot())
        fixture.pending = nil
        await refresh.value
        try expect(busyChanges == [false], "Background polling published busy-state flashes.")
        subscription.cancel()
        print("PASS background polling keeps controls enabled without busy-state flashes")
    }

    @MainActor private static func commandIsNotDroppedDuringPolling() async throws {
        let fixture = MetadataFixture()
        let media = fixture.service()
        await media.refresh()
        let oldSnapshot = try fixture.snapshot()
        fixture.shouldSuspend = true
        let refresh = Task { await media.refresh() }
        try await waitUntil { fixture.pending != nil }
        await media.command("toggle")
        try expect(fixture.commands == 1, "The play/pause click was dropped during a background poll.")
        fixture.pending?.resume(returning: oldSnapshot)
        fixture.pending = nil
        await refresh.value
        try await waitUntil { media.track?.paused == true }
        try expect(media.track?.playbackActionSymbol == "play.fill", "Paused media does not offer Play.")
        await media.command("toggle")
        try expect(media.track?.playbackActionSymbol == "pause.fill", "Playing media does not offer Pause.")
        print("PASS play/pause works during polling and stale polls cannot overwrite the result")
    }

    @MainActor private static func staleRefreshCannotReconnectAfterDisconnect() async throws {
        let fixture = MetadataFixture()
        let media = fixture.service()
        fixture.shouldSuspend = true
        let refresh = Task { await media.refresh() }
        try await waitUntil { fixture.pending != nil }
        media.disconnect()
        fixture.pending?.resume(returning: try fixture.snapshot())
        fixture.pending = nil
        await refresh.value
        try expect(media.track == nil && !media.connected, "A stale snapshot restored disconnected media.")
        print("PASS disconnect discards in-flight media snapshots")
    }

    @MainActor private static func redundantSnapshotDoesNotRepublishTrack() async throws {
        let fixture = MetadataFixture()
        let media = fixture.service()
        await media.refresh()
        var publications = 0
        let subscription = media.$track.sink { _ in publications += 1 }
        await media.refresh()
        await media.refresh()
        try expect(publications == 1, "Unchanged snapshots unnecessarily republished the player.")
        subscription.cancel()
        print("PASS identical snapshots do not invalidate the player view")
    }

    @MainActor private static func playbackMovesOnWithoutAskingAgain() async throws {
        let fixture = MetadataFixture()
        let media = fixture.service()
        await media.refresh()
        media.advance(to: Date().addingTimeInterval(30))
        try expect((media.track?.position ?? 0) >= 41, "The position stood still while media was playing.")
        await media.command("toggle")
        media.advance(to: Date().addingTimeInterval(30))
        try expect(media.track?.position == 12, "The position moved while media was paused.")
        print("PASS the position is worked out from the last report")
    }

    @MainActor private static func legacyPreferencesDefaultToRed() throws {
        let preferences = try JSONDecoder().decode(Preferences.self, from: Data("{\"appearance\":\"light\",\"fahrenheit\":true}".utf8))
        try expect(preferences.accentColor == .hotRed && preferences.appearance == .light && preferences.fahrenheit, "Legacy preferences did not migrate safely.")
        print("PASS legacy settings keep their values and default the new accent to red")
    }

    @MainActor private static func customAccentPreferencesRoundTrip() throws {
        var preferences = Preferences()
        preferences.accentColor = AccentColor(hex: 0x18A999)
        preferences.reduceMotion = true
        preferences.appearance = .dark
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
        try expect(restored.accentColor == preferences.accentColor && restored.reduceMotion && restored.appearance == .dark, "Custom accent was not persisted with the other settings.")
        print("PASS arbitrary custom accent survives a settings save and reload")
    }

    @MainActor private static func corruptAccentDoesNotResetOtherPreferences() throws {
        for value in ["\"invalid\"", "42", "null", "{}"] {
            let preferences = try JSONDecoder().decode(Preferences.self, from: Data("{\"accentColor\":\(value),\"islandWidth\":300,\"reduceMotion\":true}".utf8))
            try expect(preferences.accentColor == .hotRed && preferences.islandWidth == 300 && preferences.reduceMotion, "An invalid accent damaged unrelated preferences.")
        }
        print("PASS invalid accent settings fall back to red without discarding other preferences")
    }

    @MainActor private static func legalAcceptanceRoundTripsWithoutChangingLegacySettings() throws {
        var preferences = try JSONDecoder().decode(Preferences.self, from: Data("{\"onboardingComplete\":true}".utf8))
        try expect(preferences.acceptedLegalVersion == nil && preferences.legalAcceptedAt == nil, "Legacy settings manufactured legal acceptance.")
        preferences.acceptedLegalVersion = "2026-11-19"
        preferences.legalAcceptedAt = Date(timeIntervalSince1970: 1_795_000_000)
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
        try expect(restored.acceptedLegalVersion == preferences.acceptedLegalVersion && restored.legalAcceptedAt == preferences.legalAcceptedAt && restored.onboardingComplete, "Legal version/time did not survive a local save.")
        print("PASS legal acceptance persists locally and is not fabricated for existing users")
    }
}
