import Foundation
import DynoCore

enum SystemMediaAdapter {
    static func snapshot(bundleURL: URL = Bundle.main.bundleURL) async throws -> SystemMediaSnapshot? {
        let data = try await execute(["get", "--now", "--no-artwork"], bundleURL: bundleURL)
        return try JSONDecoder().decode(SystemMediaSnapshot?.self, from: data)
    }

    static func command(_ action: String, position: Double?, bundleURL: URL = Bundle.main.bundleURL) async throws {
        let arguments: [String]
        switch action {
        case "toggle": arguments = ["send", "2"]
        case "next": arguments = ["send", "4"]
        case "seek":
            guard let position, position.isFinite, position >= 0, position < Double(Int64.max) / 1_000_000 else {
                throw MediaError.message("This media cannot seek to that position.")
            }
            arguments = ["seek", String(Int64(position * 1_000_000))]
        default: throw MediaError.message("Unsupported system media command.")
        }
        _ = try await execute(arguments, bundleURL: bundleURL)
    }

    /// The bundled helper with the arguments every call needs, ready to run.
    fileprivate static func process(_ arguments: [String], bundleURL: URL) throws -> Process {
        let script = bundleURL.appendingPathComponent("Contents/Resources/SystemMedia/mediaremote-adapter.pl")
        let framework = bundleURL.appendingPathComponent("Contents/Frameworks/MediaRemoteAdapter.framework")
        guard FileManager.default.fileExists(atPath: script.path), FileManager.default.fileExists(atPath: framework.path) else {
            throw MediaError.message("System media helper is missing. Launch the packaged Dyno.app.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path] + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    private static func execute(_ arguments: [String], bundleURL: URL) async throws -> Data {
        let process = try process(arguments, bundleURL: bundleURL)
        return try await Task.detached(priority: .utility) {
            let output = Pipe()
            process.standardOutput = output
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: timeout)
            defer {
                timeout.cancel()
                if process.isRunning { process.terminate() }
            }
            var data = Data()
            while let chunk = try output.fileHandleForReading.read(upToCount: 8192), !chunk.isEmpty {
                guard data.count + chunk.count <= 262144 else {
                    throw MediaError.message("System media metadata exceeded the safety limit.")
                }
                data.append(chunk)
            }
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw MediaError.message("System Now Playing is unavailable or the player rejected the command. This macOS version or player may not support the bundled adapter.")
            }
            return data
        }.value
    }
}

/// Keeps one helper running that prints a line whenever the system's playing media changes.
///
/// A small shell waits on a pipe from Dyno and ends the helper when that pipe closes, so the helper
/// cannot outlive Dyno, even after a crash.
@MainActor final class SystemMediaStream {
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private var clearing: Task<Void, Never>?
    private let changed: (SystemMediaSnapshot?) -> Void

    init(changed: @escaping (SystemMediaSnapshot?) -> Void, ended: @escaping () -> Void) throws {
        self.changed = changed
        let process = try SystemMediaAdapter.process(["stream", "--no-diff", "--no-artwork", "--micros", "--debounce=200"], bundleURL: Bundle.main.bundleURL)
        let command = [process.executableURL?.path ?? ""] + (process.arguments ?? [])
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", #""$@" & exec >/dev/null; read -r _; kill $!"#, "sh"] + command
        process.standardInput = input
        process.standardOutput = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            Task { @MainActor in
                guard let self else { return }
                if data.isEmpty { self.stop(); ended() } else { self.receive(data) }
            }
        }
        try process.run()
    }

    func stop() {
        clearing?.cancel()
        output.fileHandleForReading.readabilityHandler = nil
        try? input.fileHandleForWriting.close()
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            guard let snapshot = try? SystemMediaSnapshot.streamed(Data(line)) else {
                clearSoon()
                continue
            }
            clearing?.cancel()
            changed(snapshot)
        }
        if buffer.count > 262_144 { buffer.removeAll() }
    }

    /// Players drop their details for a moment between tracks, so an empty report has to last before it counts.
    private func clearSoon() {
        clearing?.cancel()
        clearing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.changed(nil) }
        }
    }
}
