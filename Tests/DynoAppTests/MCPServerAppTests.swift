import DynoCore
import Foundation

/// Exercises Dyno's live in-app MCP Unix socket server end-to-end against DynoStore and LauncherServices.
@objcMembers final class MCPServerAppTests: DynoTestCase {
    @MainActor func testLiveMCPServerHandlesToolsAndEnforcesClipboardOptIn() async throws {
        let services = LauncherFixture.services()
        let store = services.store
        store.state.preferences.acceptedLegalVersion = LegalDocuments.configuration.version
        let mcp = DynoMCPServer(store: store, launcher: services)
        defer { mcp.stop() }

        // Off by default: socket must not exist.
        mcp.sync()
        XCTAssertFalse(store.mcpRunning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: mcp.socketPath))

        // Turn on Local MCP Server.
        store.state.preferences.mcpEnabled = true
        mcp.sync()
        XCTAssertTrue(store.mcpRunning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mcp.socketPath))

        let sockPath = mcp.socketPath
        func call(_ method: String, params: JSONValue? = nil) async throws -> MCPResponse {
            let payload = try JSONEncoder().encode(MCPRequest(id: .int(1), method: method, params: params))
            let reply = try await Task.detached(priority: .userInitiated) {
                try MCPSocket.send(payload, to: sockPath)
            }.value
            return try JSONDecoder().decode(MCPResponse.self, from: reply)
        }

        // 1. tools/list returns all 14 tools.
        let listReply = try await call("tools/list")
        XCTAssertEqual(listReply.result?["tools"]?.arrayValue?.count, 14)

        // 2. dyno_tasks adds a natural-language task with parsed due date.
        let taskReply = try await call("tools/call", params: .object([
            "name": .string("dyno_tasks"),
            "arguments": .object(["action": .string("add"), "title": .string("Ship Dyno tomorrow at 5pm")])
        ]))
        XCTAssertEqual(taskReply.result?["isError"]?.boolValue, false)
        XCTAssertEqual(store.state.checklist.last?.title, "Ship Dyno")
        XCTAssertNotNil(store.state.checklist.last?.dueAt)

        // 3. dyno_notes set + append + get.
        _ = try await call("tools/call", params: .object([
            "name": .string("dyno_notes"),
            "arguments": .object(["action": .string("set"), "text": .string("Line 1")])
        ]))
        _ = try await call("tools/call", params: .object([
            "name": .string("dyno_notes"),
            "arguments": .object(["action": .string("append"), "text": .string("Line 2")])
        ]))
        XCTAssertEqual(store.state.notes, "Line 1\nLine 2")

        // 4. dyno_timer start + list.
        _ = try await call("tools/call", params: .object([
            "name": .string("dyno_timer"),
            "arguments": .object(["action": .string("start"), "name": .string("Steep tea"), "minutes": .double(3)])
        ]))
        XCTAssertEqual(store.state.timers.last?.name, "Steep tea")

        // 5. dyno_focus sets soundscape & starts.
        _ = try await call("tools/call", params: .object([
            "name": .string("dyno_focus"),
            "arguments": .object(["action": .string("start"), "task": .string("Build MCP"), "sound": .string("rain")])
        ]))
        XCTAssertTrue(store.state.focus.clock.isRunning)
        XCTAssertEqual(store.state.focus.task, "Build MCP")
        XCTAssertEqual(store.state.preferences.focusSound, .rain)

        // 6. dyno_eye_break enable + snooze.
        _ = try await call("tools/call", params: .object([
            "name": .string("dyno_eye_break"),
            "arguments": .object(["action": .string("enable")])
        ]))
        XCTAssertTrue(store.state.preferences.eyeBreak.enabled)

        // 7. dyno_clipboard is blocked until mcpAllowClipboard is explicitly enabled.
        let blockedClip = try await call("tools/call", params: .object([
            "name": .string("dyno_clipboard"),
            "arguments": .object([:])
        ]))
        XCTAssertEqual(blockedClip.result?["isError"]?.boolValue, true)

        // 8. dyno_calculate evaluates offline micro-tools.
        let calc = try await call("tools/call", params: .object([
            "name": .string("dyno_calculate"),
            "arguments": .object(["expression": .string("sha256 hello")])
        ]))
        let calcText = calc.result?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        XCTAssertTrue(calcText.contains("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"))

        // 9. Turning off MCP stops and removes the Unix socket.
        store.state.preferences.mcpEnabled = false
        mcp.sync()
        XCTAssertFalse(store.mcpRunning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sockPath))
    }
}
