import AppKit
import DynoCore
import MediaPlayer

@MainActor final class SilentMediaFixture {
    private let center = MPNowPlayingInfoCenter.default()
    private let commands = MPRemoteCommandCenter.shared()
    private var targets: [(MPRemoteCommand, Any)] = []
    private var playing = true
    private var position: Double = 12

    init() {
        let toggle = commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        targets.append((commands.togglePlayPauseCommand, toggle))
        commands.togglePlayPauseCommand.isEnabled = true
        let seek = commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.seek(position) }
            return .success
        }
        targets.append((commands.changePlaybackPositionCommand, seek))
        commands.changePlaybackPositionCommand.isEnabled = true
        publish()
    }

    private func toggle() { playing.toggle(); publish() }
    private func seek(_ value: Double) { position = value; publish() }
    private func publish() {
        center.nowPlayingInfo = [MPMediaItemPropertyTitle: "Dyno silent integration fixture", MPMediaItemPropertyArtist: "Dyno QA", MPMediaItemPropertyPlaybackDuration: 120, MPNowPlayingInfoPropertyElapsedPlaybackTime: position, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0]
        center.playbackState = playing ? .playing : .paused
    }
    func stop() {
        for (command, target) in targets { command.removeTarget(target) }
        center.playbackState = .stopped
        center.nowPlayingInfo = nil
    }
}

@main struct SystemMediaSmoke {
    @MainActor static func main() async throws {
        let app = URL(fileURLWithPath: CommandLine.arguments[1])
        guard try await SystemMediaAdapter.snapshot(bundleURL: app) == nil else {
            print("SKIP silent fixture: existing system media was left untouched.")
            return
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let fixture = SilentMediaFixture()
        defer { fixture.stop() }
        try await expect(app: app, playing: true)
        print("PASS real system adapter detects the silent Now Playing fixture")
        try await SystemMediaAdapter.command("toggle", position: nil, bundleURL: app)
        try await expect(app: app, playing: false)
        print("PASS system play/pause command reaches the fixture")
        try await SystemMediaAdapter.command("seek", position: 30, bundleURL: app)
        try await expect(app: app, playing: false, position: 30)
        print("PASS system seek command updates the fixture timeline")
    }

    private static func expect(app: URL, playing: Bool, position: Double? = nil) async throws {
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(200))
            if let snapshot = try await SystemMediaAdapter.snapshot(bundleURL: app), snapshot.title == "Dyno silent integration fixture", snapshot.playing == playing {
                let expectedAction = playing ? "pause.fill" : "play.fill"
                guard snapshot.track(sourceName: "Fixture")?.playbackActionSymbol == expectedAction else {
                    throw MediaError.message("The live player snapshot produced the wrong playback action.")
                }
                if let position, abs((snapshot.elapsedTimeNow ?? snapshot.elapsedTime ?? -1) - position) > 1 { continue }
                return
            }
        }
        throw MediaError.message("System media fixture was not detected or its state did not update.")
    }
}
