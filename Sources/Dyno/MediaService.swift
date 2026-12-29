import AppKit
import Foundation
import DynoCore

enum MediaBrowser: String, CaseIterable, Identifiable {
    case system = "System Now Playing", safari = "Safari", chrome = "Google Chrome"
    var id: String { rawValue }
    var bundleIdentifier: String {
        switch self {
        case .system: return ""
        case .safari: return "com.apple.Safari"
        case .chrome: return "com.google.Chrome"
        }
    }
}

typealias YouTubeState = BrowserMediaTrack

@MainActor final class MediaService: ObservableObject {
    @Published var browser: MediaBrowser = .system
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
    private var lastBrowserPoll = Date.distantPast
    private let loadSystemSnapshot: () async throws -> SystemMediaSnapshot?
    private let sendSystemCommand: (String, Double?) async throws -> Void

    init(loadSystemSnapshot: @escaping () async throws -> SystemMediaSnapshot? = { try await SystemMediaAdapter.snapshot() }, sendSystemCommand: @escaping (String, Double?) async throws -> Void = { action, position in try await SystemMediaAdapter.command(action, position: position) }) {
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
    /// Called once a second. The system reports changes by itself; browser tabs have to be asked.
    func keepCurrent(at date: Date, visible: Bool) {
        guard connected else { return }
        if browser == .system {
            if stream == nil, date >= streamRetry { listen(at: date) }
            if visible { advance(to: date) }
        } else {
            stopListening()
            guard date.timeIntervalSince(lastBrowserPoll) >= (visible ? 3 : 10) else { return }
            lastBrowserPoll = date
            Task { await refresh() }
        }
    }
    /// Moves the position on from the last report, without asking the player again.
    func advance(to date: Date) {
        guard browser == .system, let systemSnapshot else { return }
        publish(systemSnapshot, at: date)
    }
    private func listen(at date: Date) {
        streamRetry = date.addingTimeInterval(30)
        do {
            stream = try SystemMediaStream { [weak self] snapshot in
                guard let self, self.connected, self.browser == .system, !self.busy else { return }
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
        let requestedBrowser = browser
        do {
            if requestedBrowser == .system {
                let snapshot = try await loadSystemSnapshot()
                guard connected, browser == requestedBrowser, revision == requestedRevision else { return }
                publish(snapshot, at: nil)
                return
            }
            let text = try await executeJavaScript(Self.metadata)
            guard connected, browser == requestedBrowser, revision == requestedRevision else { return }
            if text == "null" || text.isEmpty {
                track = nil
                error = "Open a YouTube video in \(browser.rawValue)."
            } else {
                track = try JSONDecoder().decode(YouTubeState.self, from: Data(text.utf8))
                error = nil
            }
        } catch {
            guard connected, browser == requestedBrowser, revision == requestedRevision else { return }
            connected = requestedBrowser == .system
            track = nil
            self.error = requestedBrowser == .system ? error.localizedDescription : "\(error.localizedDescription) Allow Dyno under Privacy & Security → Automation. The browser also needs ‘Allow JavaScript from Apple Events’ enabled manually."
        }
    }
    func command(_ action: String, position: Double? = nil) async {
        guard connected, !busy else { return }
        revision += 1
        if browser == .system {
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
            return
        }
        let script: String
        switch action {
        case "toggle": script = "var v=document.querySelector('video');if(v){if(v.paused){v.play()}else{v.pause()}}"
        case "next": script = "document.querySelector('.ytp-next-button')?.click()"
        case "back": script = "var v=document.querySelector('video');if(v){v.currentTime=Math.max(0,v.currentTime-10)}"
        case "seek":
            guard let position, position.isFinite else { return }
            script = "var v=document.querySelector('video');if(v&&Number.isFinite(v.duration)){v.currentTime=Math.min(v.duration,Math.max(0,\(position)))}"
        default: return
        }
        busy = true
        do { _ = try await executeJavaScript("(()=>{\(script);return 'ok'})()") }
        catch { self.error = error.localizedDescription }
        busy = false
        await refresh()
    }
    private static let metadata = """
    (()=>{const v=document.querySelector('video');if(!v)return 'null';return JSON.stringify({title:document.querySelector('h1.ytd-watch-metadata yt-formatted-string')?.textContent?.trim()||document.title.replace(/ - YouTube$/,''),author:document.querySelector('#owner #channel-name a')?.textContent?.trim()||'YouTube',paused:v.paused,position:Number.isFinite(v.currentTime)?v.currentTime:0,duration:Number.isFinite(v.duration)?v.duration:null,url:location.href})})()
    """

    private func executeJavaScript(_ javaScript: String) async throws -> String {
        let browserName = browser.rawValue
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == browser.bundleIdentifier }) else {
            throw MediaError.message("\(browserName) is not running.")
        }
        let escaped = javaScript.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let invocation = browser == .safari ? "do JavaScript \"\(escaped)\" in browserTab" : "execute browserTab javascript \"\(escaped)\""
        let urlExpression = browser == .safari ? "URL of browserTab" : "URL of browserTab"
        let script = """
        with timeout of 5 seconds
          tell application "\(browserName)"
            repeat with browserWindow in windows
              repeat with browserTab in tabs of browserWindow
                set pageURL to \(urlExpression)
                if pageURL starts with "https://www.youtube.com/watch" or pageURL starts with "https://www.youtube.com/shorts/" or pageURL starts with "https://music.youtube.com/watch" then
                  return \(invocation)
                end if
              end repeat
            end repeat
            return "null"
          end tell
        end timeout
        """
        return try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let output = Pipe()
            let errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let errorData = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw MediaError.message(String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Browser connection failed.")
            }
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }.value
    }
}
