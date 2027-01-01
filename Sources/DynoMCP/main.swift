import DynoCore
import Foundation

/// Standalone native stdio Model Context Protocol (MCP) helper shipped at
/// `Dyno.app/Contents/Helpers/DynoMCP`.
///
/// Speaks newline-delimited JSON-RPC 2.0 on stdin/stdout so Claude Code, Codex,
/// Antigravity, Cursor, and any MCP client can invoke Dyno's local tools.
/// Forwards live app tools to Dyno's owner-only local Unix socket (`mcp.sock`)
/// and can also execute stateless offline tools when MCP is enabled in Dyno's settings.
enum DynoMCPMain {
    private static let serverVersion = "1.2.1"

    static func run() {
        let args = CommandLine.arguments
        if args.contains("--version") {
            writeLine("DynoMCP \(serverVersion)")
            return
        }
        if args.contains("--tools") {
            for tool in MCPCatalog.tools {
                writeLine("\(tool.name): \(tool.description)")
            }
            return
        }

        let socketPath = MCPSocket.socketPath()
        let decoder = JSONDecoder()

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard let data = trimmed.data(using: .utf8) else { continue }

            let request: MCPRequest
            do {
                request = try decoder.decode(MCPRequest.self, from: data)
            } catch {
                emit(MCPResponse(id: nil, error: MCPError(code: -32700, message: "Parse error: \(error.localizedDescription)")))
                continue
            }

            // JSON-RPC notifications have no `id` and must not receive a response.
            if request.id == nil && request.method.hasPrefix("notifications/") {
                continue
            }

            let response = handle(request, rawLine: data, socketPath: socketPath)
            if request.id != nil {
                emit(response)
            }
        }
    }

    private static func handle(_ request: MCPRequest, rawLine: Data, socketPath: String) -> MCPResponse {
        switch request.method {
        case "initialize":
            return MCPResponse(id: request.id, result: MCPCatalog.initializeResult(version: serverVersion))

        case "ping":
            return MCPResponse(id: request.id, result: .object([:]))

        case "tools/list":
            return MCPResponse(id: request.id, result: .object(["tools": .array(MCPCatalog.tools.map(\.jsonValue))]))

        case "resources/list":
            return MCPResponse(id: request.id, result: .object(["resources": .array([])]))

        case "prompts/list":
            return MCPResponse(id: request.id, result: .object(["prompts": .array([])]))

        case "tools/call":
            guard let name = request.params?["name"]?.stringValue else {
                return MCPResponse(id: request.id, error: MCPError(code: -32602, message: "Missing tool name."))
            }
            // 1. Prefer the live Dyno.app socket when Dyno is running with Local MCP enabled.
            if let rawReply = try? MCPSocket.send(rawLine, to: socketPath),
               let decoded = try? JSONDecoder().decode(MCPResponse.self, from: rawReply) {
                return decoded
            }
            // 2. If Dyno isn't open right now, allow stateless local tools when MCP is enabled in saved preferences.
            if MCPStatelessTools.statelessNames.contains(name), isMCPEnabledInSavedState() {
                let arguments = request.params?["arguments"]?.objectValue ?? [:]
                if let result = MCPStatelessTools.execute(name: name, arguments: arguments) {
                    return MCPResponse(id: request.id, result: result)
                }
            }
            return MCPResponse(
                id: request.id,
                result: MCPCatalog.toolResult(
                    text: "Dyno is not listening for MCP requests. Open Dyno and turn on Settings → Local MCP Server.",
                    isError: true
                )
            )

        default:
            return MCPResponse(id: request.id, error: MCPError(code: -32601, message: "Method not found: \(request.method)"))
        }
    }

    /// Reads the opt-in `preferences.mcpEnabled` flag from Dyno's local state file without decoding full UI types.
    private static func isMCPEnabledInSavedState() -> Bool {
        let stateURL = DynoFolders.support.appendingPathComponent("state.json")
        guard let data = try? Data(contentsOf: stateURL),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return false
        }
        return root["preferences"]?["mcpEnabled"]?.boolValue == true
    }

    private static func emit(_ response: MCPResponse) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(response), let text = String(data: data, encoding: .utf8) else { return }
        writeLine(text)
    }

    private static func writeLine(_ text: String) {
        var bytes = Data(text.utf8)
        bytes.append(0x0A)
        FileHandle.standardOutput.write(bytes)
    }
}

DynoMCPMain.run()
