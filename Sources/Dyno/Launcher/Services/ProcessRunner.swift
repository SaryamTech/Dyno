import Foundation

struct ProcessResult: Sendable { var output, errors: String; var status: Int32 }

/// Runs a program and collects what it prints, with a time limit and a size limit.
enum ProcessRunner {
    static func run(_ program: String, _ arguments: [String], folder: URL? = nil, environment: [String: String] = [:], timeout: TimeInterval = 60) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(with: Result { try runAndWait(program, arguments, folder: folder, environment: environment, timeout: timeout) })
            }
        }
    }
    private static func runAndWait(_ program: String, _ arguments: [String], folder: URL?, environment: [String: String], timeout: TimeInterval) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        if let folder { process.currentDirectoryURL = folder }
        if !environment.isEmpty { process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 } }
        process.standardInput = FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let limit = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: limit)
        defer { limit.cancel() }
        // Both pipes are read at the same time, so neither can fill up and stall the program.
        let texts = Texts()
        DispatchQueue.concurrentPerform(iterations: 2) { index in
            let text = read(index == 0 ? output : errors)
            texts.lock.withLock { if index == 0 { texts.output = text } else { texts.errors = text } }
        }
        process.waitUntilExit()
        return ProcessResult(output: String(decoding: texts.output, as: UTF8.self), errors: String(decoding: texts.errors, as: UTF8.self), status: process.terminationStatus)
    }
    private final class Texts: @unchecked Sendable { let lock = NSLock(); var output = Data(), errors = Data() }
    private static func read(_ pipe: Pipe) -> Data {
        var data = Data()
        while let chunk = try? pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty { if data.count < 2_000_000 { data.append(chunk) } }
        return data
    }
    /// AppleScript in its own process, so a permission request never freezes Dyno.
    static func appleScript(_ source: String) async throws {
        let result = try await run("/usr/bin/osascript", ["-e", source], timeout: 120)
        guard result.status == 0 else {
            if result.errors.contains("-1743") { throw DynoError("Allow Dyno to control this app under Privacy & Security → Automation, then try again.") }
            if result.errors.contains("-128") { throw CancellationError() }
            throw DynoError(result.errors.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
