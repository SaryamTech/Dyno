import CryptoKit
import Darwin
import Foundation

// MARK: - Strict JSON Value

/// Type-safe JSON representation for MCP JSON-RPC 2.0 payloads and tool schemas.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int.self) { self = .int(value) }
        else if let value = try? container.decode(Double.self) { self = .double(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else if let value = try? container.decode([String: JSONValue].self) { self = .object(value) }
        else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value") }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    public var stringValue: String? { if case .string(let value) = self { return value }; return nil }
    public var intValue: Int? {
        switch self {
        case .int(let value): return value
        case .double(let value): return Int(value)
        default: return nil
        }
    }
    public var doubleValue: Double? {
        switch self {
        case .double(let value): return value
        case .int(let value): return Double(value)
        default: return nil
        }
    }
    public var boolValue: Bool? { if case .bool(let value) = self { return value }; return nil }
    public var arrayValue: [JSONValue]? { if case .array(let value) = self { return value }; return nil }
    public var objectValue: [String: JSONValue]? { if case .object(let value) = self { return value }; return nil }

    public subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }
}

// MARK: - MCP JSON-RPC 2.0 Framing

public struct MCPRequest: Codable, Equatable, Sendable {
    public var jsonrpc: String
    public var id: JSONValue?
    public var method: String
    public var params: JSONValue?

    public init(jsonrpc: String = "2.0", id: JSONValue? = nil, method: String, params: JSONValue? = nil) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct MCPError: Codable, Equatable, Sendable {
    public var code: Int
    public var message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}

public struct MCPResponse: Codable, Equatable, Sendable {
    public var jsonrpc: String
    public var id: JSONValue?
    public var result: JSONValue?
    public var error: MCPError?

    public init(id: JSONValue?, result: JSONValue) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = result
        self.error = nil
    }

    public init(id: JSONValue?, error: MCPError) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = nil
        self.error = error
    }
}

public struct MCPToolDefinition: Codable, Equatable, Sendable {
    public var name: String
    public var description: String
    public var inputSchema: JSONValue

    public init(name: String, description: String, inputSchema: JSONValue) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }

    public var jsonValue: JSONValue {
        .object([
            "name": .string(name),
            "description": .string(description),
            "inputSchema": inputSchema
        ])
    }
}

// MARK: - MCP Tool Catalog & Response Builders

public enum MCPCatalog {
    public static let protocolVersion = "2024-11-05"
    public static let serverName = "dyno"

    public static func toolResult(text: String, isError: Bool = false) -> JSONValue {
        .object([
            "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
            "isError": .bool(isError)
        ])
    }

    public static func toolResult(json value: JSONValue, isError: Bool = false) -> JSONValue {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let text = (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return toolResult(text: text, isError: isError)
    }

    private static func schema(properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        var dict: [String: JSONValue] = [
            "type": .string("object"),
            "properties": .object(properties)
        ]
        if !required.isEmpty {
            dict["required"] = .array(required.map { .string($0) })
        }
        return .object(dict)
    }

    private static func prop(_ type: String, _ description: String, enumValues: [String]? = nil) -> JSONValue {
        var dict: [String: JSONValue] = ["type": .string(type), "description": .string(description)]
        if let enumValues { dict["enum"] = .array(enumValues.map { .string($0) }) }
        return .object(dict)
    }

    public static let tools: [MCPToolDefinition] = [
        MCPToolDefinition(
            name: "dyno_status",
            description: "Read Dyno's current state: active focus session, running timers, smart eye-break countdown, Now Playing track, battery, notes count, and shelf count.",
            inputSchema: schema(properties: [:])
        ),
        MCPToolDefinition(
            name: "dyno_focus",
            description: "Control Dyno's Pomodoro focus session, task label, or ambient sound.",
            inputSchema: schema(properties: [
                "action": prop("string", "Action to perform.", enumValues: ["status", "start", "pause", "toggle", "skip", "restart", "reset"]),
                "task": prop("string", "Optional task label to set for the focus session."),
                "sound": prop("string", "Optional focus sound to set.", enumValues: ["off", "rain", "brownNoise", "pinkNoise", "metronome"])
            ], required: ["action"])
        ),
        MCPToolDefinition(
            name: "dyno_timer",
            description: "List, create, toggle, or delete named countdown timers on the island.",
            inputSchema: schema(properties: [
                "action": prop("string", "Timer action.", enumValues: ["list", "start", "toggle", "delete"]),
                "name": prop("string", "Name for a new timer (used with start)."),
                "minutes": prop("number", "Duration in minutes between 0.1 and 1440 (used with start)."),
                "id": prop("string", "Timer UUID string (used with toggle or delete).")
            ], required: ["action"])
        ),
        MCPToolDefinition(
            name: "dyno_eye_break",
            description: "Check or control Dyno's smart 20-20-20 eye-strain and posture break timer.",
            inputSchema: schema(properties: [
                "action": prop("string", "Eye break action.", enumValues: ["status", "enable", "disable", "take_now", "snooze", "skip", "pause"]),
                "minutes": prop("integer", "Snooze duration in minutes (default 5).")
            ], required: ["action"])
        ),
        MCPToolDefinition(
            name: "dyno_notes",
            description: "Read, append to, or replace Dyno's local scratchpad note.",
            inputSchema: schema(properties: [
                "action": prop("string", "Notes action.", enumValues: ["get", "append", "set"]),
                "text": prop("string", "Text to append or set.")
            ], required: ["action"])
        ),
        MCPToolDefinition(
            name: "dyno_tasks",
            description: "List, add (with natural-language due dates like 'tomorrow 5pm'), complete, or delete tasks in Dyno's checklist.",
            inputSchema: schema(properties: [
                "action": prop("string", "Task action.", enumValues: ["list", "add", "toggle", "delete", "clear_completed"]),
                "title": prop("string", "Task text to add (supports natural dates like 'Call Alex tomorrow 3pm')."),
                "id": prop("string", "Task UUID string (used with toggle or delete).")
            ], required: ["action"])
        ),
        MCPToolDefinition(
            name: "dyno_shelf",
            description: "List files on Dyno's Drop Shelf or add a local file copy to the shelf.",
            inputSchema: schema(properties: [
                "action": prop("string", "Shelf action.", enumValues: ["list", "add", "remove"]),
                "path": prop("string", "Absolute path of a file to copy onto the shelf (used with add)."),
                "id": prop("string", "Shelf item UUID string (used with remove).")
            ], required: ["action"])
        ),
        MCPToolDefinition(
            name: "dyno_clipboard",
            description: "Search recent clipboard history (requires both Clipboard History and MCP Clipboard Access to be enabled in Dyno settings).",
            inputSchema: schema(properties: [
                "query": prop("string", "Optional filter query."),
                "limit": prop("integer", "Maximum entries to return (1-25, default 10).")
            ])
        ),
        MCPToolDefinition(
            name: "dyno_search_files",
            description: "Search local files in the home folder using Spotlight with plain-English filters (e.g. 'pdfs from last week over 5mb', 'screenshots today').",
            inputSchema: schema(properties: [
                "query": prop("string", "Plain-English file search query."),
                "limit": prop("integer", "Maximum results to return (1-50, default 15).")
            ], required: ["query"])
        ),
        MCPToolDefinition(
            name: "dyno_ocr",
            description: "Extract text from a local image file on this Mac using Apple Vision (100% offline).",
            inputSchema: schema(properties: [
                "path": prop("string", "Absolute path to an image file (png, jpg, heic, tiff).")
            ], required: ["path"])
        ),
        MCPToolDefinition(
            name: "dyno_pdf_tool",
            description: "Run offline local PDF operations using PDFKit: info, merge, split, compress, images_to_pdf, pdf_to_images.",
            inputSchema: schema(properties: [
                "operation": prop("string", "PDF operation.", enumValues: ["info", "merge", "split", "compress", "images_to_pdf", "pdf_to_images"]),
                "path": prop("string", "Input PDF path (for info, split, compress, pdf_to_images)."),
                "paths": .object(["type": .string("array"), "items": .object(["type": .string("string")]), "description": .string("Input file paths (for merge or images_to_pdf).")]),
                "output": prop("string", "Optional output file or folder path."),
                "from_page": prop("integer", "Start page (1-based, for split)."),
                "to_page": prop("integer", "End page (1-based, for split)."),
                "quality": prop("number", "JPEG quality 0.2-0.95 (for compress, default 0.65).")
            ], required: ["operation"])
        ),
        MCPToolDefinition(
            name: "dyno_image_tool",
            description: "Run offline local image operations using ImageIO/CoreImage: info, compress, convert, resize, strip_metadata, qr_code.",
            inputSchema: schema(properties: [
                "operation": prop("string", "Image operation.", enumValues: ["info", "compress", "convert", "resize", "strip_metadata", "qr_code"]),
                "path": prop("string", "Input image path (all operations except qr_code)."),
                "output": prop("string", "Optional output file path."),
                "format": prop("string", "Target format for convert.", enumValues: ["png", "jpeg", "heic", "tiff"]),
                "max_dimension": prop("integer", "Max width/height in pixels for resize (16-16384)."),
                "quality": prop("number", "Lossy compression quality 0.15-0.95 (default 0.72)."),
                "text": prop("string", "Payload text for qr_code generation.")
            ], required: ["operation"])
        ),
        MCPToolDefinition(
            name: "dyno_calculate",
            description: "Evaluate math expressions, unit conversions, time zones, or offline developer micro-tools (uuid, pass, b64, url, sha256, json, count, epoch).",
            inputSchema: schema(properties: [
                "expression": prop("string", "Expression or micro-tool command (e.g. '125 kg in lb', 'sha256 hello', 'uuid', 'json {\"a\":1}').")
            ], required: ["expression"])
        ),
        MCPToolDefinition(
            name: "dyno_notify",
            description: "Display a short local toast message in Dyno's island or launcher notice panel.",
            inputSchema: schema(properties: [
                "message": prop("string", "Short message to show (up to 240 characters).")
            ], required: ["message"])
        )
    ]

    public static func initializeResult(version: String) -> JSONValue {
        .object([
            "protocolVersion": .string(protocolVersion),
            "capabilities": .object([
                "tools": .object(["listChanged": .bool(false)])
            ]),
            "serverInfo": .object([
                "name": .string(serverName),
                "version": .string(version)
            ])
        ])
    }
}

// MARK: - Local Unix Domain Socket Transport

public enum MCPSocket {
    public enum SocketError: LocalizedError, Sendable {
        case failed(String)
        case unavailable(String)

        public var errorDescription: String? {
            switch self {
            case .failed(let message), .unavailable(let message): return message
            }
        }
    }

    /// Computes a safe <= 100-byte Unix domain socket path corresponding to Dyno's support directory.
    public static func socketPath(supportDirectory: URL = DynoFolders.support) -> String {
        let preferred = supportDirectory.appendingPathComponent("mcp.sock").path
        if preferred.utf8.count < 100 { return preferred }
        let digest = SHA256.hash(data: Data(supportDirectory.path.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return "/tmp/dyno-mcp-\(digest).sock"
    }

    /// Sends one newline-delimited JSON-RPC payload to Dyno's local Unix socket and reads one newline-delimited response.
    public static func send(_ payload: Data, to path: String, timeoutSeconds: Int = 15) throws -> Data {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SocketError.failed("Could not create local socket (\(errno)).") }
        defer { Darwin.close(fd) }

        var timeout = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var addr = makeAddress(path: path)
        let connectStatus = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectStatus == 0 else {
            throw SocketError.unavailable("Dyno is not listening for MCP requests. Open Dyno and enable Local MCP Server in Settings.")
        }

        var framed = payload
        framed.append(0x0A)
        try writeAll(framed, to: fd)
        Darwin.shutdown(fd, SHUT_WR)

        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                response.append(buffer, count: count)
                if response.contains(0x0A) { break }
                if response.count > 4_194_304 { throw SocketError.failed("MCP response exceeded 4 MB.") }
            } else if count == 0 {
                break
            } else {
                if errno == EINTR { continue }
                throw SocketError.failed("Failed reading MCP response (\(errno)).")
            }
        }
        if let newline = response.firstIndex(of: 0x0A) {
            return Data(response[..<newline])
        }
        return response
    }

    static func makeAddress(path: String) -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8.prefix(MemoryLayout.size(ofValue: addr.sun_path) - 1))
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in bytes.enumerated() { raw[index] = byte }
        }
        return addr
    }

    static func writeAll(_ data: Data, to fd: Int32) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < data.count {
                let n = Darwin.write(fd, base.advanced(by: written), data.count - written)
                if n > 0 {
                    written += n
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    throw SocketError.failed("Socket write failed (\(errno)).")
                }
            }
        }
    }
}

/// Lightweight owner-only (`0600`) POSIX Unix domain socket server for local MCP clients.
public final class MCPSocketServer: @unchecked Sendable {
    public let path: String
    private let handler: @Sendable (Data) async -> Data
    private let acceptQueue = DispatchQueue(label: "com.Saryam.Dyno.mcp.accept", qos: .utility)
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var running = false

    public init(path: String = MCPSocket.socketPath(), handler: @escaping @Sendable (Data) async -> Data) {
        self.path = path
        self.handler = handler
    }

    public var isRunning: Bool { lock.withLock { running } }

    public func start() throws {
        let alreadyRunning = lock.withLock { running }
        guard !alreadyRunning else { return }

        let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        Darwin.unlink(path)

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw MCPSocket.SocketError.failed("Failed to create MCP socket (\(errno)).") }

        var addr = MCPSocket.makeAddress(path: path)
        let bindStatus = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindStatus == 0 else {
            let err = errno
            Darwin.close(fd)
            throw MCPSocket.SocketError.failed("Failed to bind MCP socket at \(path) (\(err)).")
        }
        // Restrict socket strictly to the current macOS user.
        Darwin.chmod(path, 0o600)

        guard Darwin.listen(fd, 16) == 0 else {
            let err = errno
            Darwin.close(fd)
            Darwin.unlink(path)
            throw MCPSocket.SocketError.failed("Failed to listen on MCP socket (\(err)).")
        }

        lock.withLock {
            listenFD = fd
            running = true
        }

        acceptQueue.async { [weak self] in
            self?.acceptLoop(fd: fd)
        }
    }

    public func stop() {
        let fd: Int32 = lock.withLock {
            running = false
            let current = listenFD
            listenFD = -1
            return current
        }
        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
        Darwin.unlink(path)
    }

    deinit { stop() }

    private func acceptLoop(fd: Int32) {
        while isRunning {
            let clientFD = Darwin.accept(fd, nil, nil)
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }
            Task.detached(priority: .userInitiated) { [handler] in
                Self.handleClient(fd: clientFD, handler: handler)
            }
        }
    }

    private static func handleClient(fd: Int32, handler: @escaping @Sendable (Data) async -> Data) {
        defer { Darwin.close(fd) }
        var timeout = timeval(tv_sec: 15, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var incoming = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                incoming.append(buffer, count: count)
                if incoming.contains(0x0A) || incoming.count > 4_194_304 { break }
            } else if count == 0 {
                break
            } else {
                if errno == EINTR { continue }
                return
            }
        }
        let line: Data
        if let newline = incoming.firstIndex(of: 0x0A) {
            line = Data(incoming[..<newline])
        } else {
            line = incoming
        }
        guard !line.isEmpty else { return }

        let semaphore = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var data = Data() }
        let box = Box()
        Task {
            box.data = await handler(line)
            semaphore.signal()
        }
        semaphore.wait()

        var out = box.data
        out.append(0x0A)
        try? MCPSocket.writeAll(out, to: fd)
    }
}

// MARK: - Copyable Client Setup Helpers

public enum MCPSetupGuide {
    public static func helperPath(bundleURL: URL = Bundle.main.bundleURL) -> String {
        let candidate = bundleURL.appendingPathComponent("Contents/Helpers/DynoMCP").path
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        return "/Applications/Dyno.app/Contents/Helpers/DynoMCP"
    }

    public static func claudeCodeCommand(helperPath: String = MCPSetupGuide.helperPath()) -> String {
        "claude mcp add dyno -- \"\(helperPath)\""
    }

    public static func codexCommand(helperPath: String = MCPSetupGuide.helperPath()) -> String {
        "codex mcp add dyno -- \"\(helperPath)\""
    }

    public static func jsonSnippet(helperPath: String = MCPSetupGuide.helperPath()) -> String {
        """
        {
          "mcpServers": {
            "dyno": {
              "command": "\(helperPath)"
            }
          }
        }
        """
    }
}
