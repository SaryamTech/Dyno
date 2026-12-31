import DynoCore
import Foundation

/// Runs Dyno's opt-in local MCP Unix socket server inside Dyno.app.
/// Serves live state tools on `@MainActor` and offline file/OCR/calc tools on background tasks.
@MainActor final class DynoMCPServer {
    private unowned let store: DynoStore
    private unowned let launcher: LauncherServices
    private var server: MCPSocketServer?

    init(store: DynoStore, launcher: LauncherServices) {
        self.store = store
        self.launcher = launcher
    }

    var socketPath: String { MCPSocket.socketPath(supportDirectory: store.supportURL) }

    func sync() {
        let shouldRun = !store.needsOnboarding && store.state.preferences.mcpEnabled
        if shouldRun {
            guard server?.isRunning != true else {
                store.mcpRunning = true
                store.mcpError = nil
                return
            }
            let listener = MCPSocketServer(path: socketPath) { [weak self] data in
                guard let self else {
                    return Self.encode(MCPResponse(id: nil, error: MCPError(code: -32603, message: "Dyno is shutting down.")))
                }
                return await self.handleRaw(data)
            }
            do {
                try listener.start()
                server = listener
                store.mcpRunning = true
                store.mcpError = nil
            } catch {
                store.mcpRunning = false
                store.mcpError = error.localizedDescription
            }
        } else {
            stop()
        }
    }

    func stop() {
        server?.stop()
        server = nil
        store.mcpRunning = false
        store.mcpError = nil
    }

    nonisolated private static func encode(_ response: MCPResponse) -> Data {
        (try? JSONEncoder().encode(response)) ?? Data("{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32603,\"message\":\"Encoding failure\"}}".utf8)
    }

    nonisolated private func handleRaw(_ data: Data) async -> Data {
        let request: MCPRequest
        do {
            request = try JSONDecoder().decode(MCPRequest.self, from: data)
        } catch {
            return Self.encode(MCPResponse(id: nil, error: MCPError(code: -32700, message: "Invalid JSON-RPC request: \(error.localizedDescription)")))
        }

        switch request.method {
        case "initialize":
            let version = await MainActor.run { LegalDocuments.configuration.version }
            return Self.encode(MCPResponse(id: request.id, result: MCPCatalog.initializeResult(version: version)))
        case "ping":
            return Self.encode(MCPResponse(id: request.id, result: .object([:])))
        case "tools/list":
            return Self.encode(MCPResponse(id: request.id, result: .object(["tools": .array(MCPCatalog.tools.map(\.jsonValue))])))
        case "resources/list":
            return Self.encode(MCPResponse(id: request.id, result: .object(["resources": .array([])])))
        case "prompts/list":
            return Self.encode(MCPResponse(id: request.id, result: .object(["prompts": .array([])])))
        case "tools/call":
            guard let name = request.params?["name"]?.stringValue else {
                return Self.encode(MCPResponse(id: request.id, error: MCPError(code: -32602, message: "Missing tool name.")))
            }
            let args = request.params?["arguments"]?.objectValue ?? [:]
            if MCPStatelessTools.statelessNames.contains(name) {
                let result = await Task.detached(priority: .userInitiated) {
                    MCPStatelessTools.execute(name: name, arguments: args)
                }.value ?? MCPCatalog.toolResult(text: "Tool failed.", isError: true)
                return Self.encode(MCPResponse(id: request.id, result: result))
            }
            let result = await runAppTool(name: name, arguments: args)
            return Self.encode(MCPResponse(id: request.id, result: result))
        default:
            return Self.encode(MCPResponse(id: request.id, error: MCPError(code: -32601, message: "Method not found: \(request.method)")))
        }
    }

    private func runAppTool(name: String, arguments args: [String: JSONValue]) -> JSONValue {
        switch name {
        case "dyno_status":
            return toolStatus()
        case "dyno_focus":
            return toolFocus(args)
        case "dyno_timer":
            return toolTimer(args)
        case "dyno_eye_break":
            return toolEyeBreak(args)
        case "dyno_notes":
            return toolNotes(args)
        case "dyno_tasks":
            return toolTasks(args)
        case "dyno_shelf":
            return toolShelf(args)
        case "dyno_clipboard":
            return toolClipboard(args)
        case "dyno_notify":
            return toolNotify(args)
        default:
            return MCPCatalog.toolResult(text: "Unknown tool: \(name)", isError: true)
        }
    }

    private func toolStatus() -> JSONValue {
        let now = Date()
        let focus = store.state.focus
        let runningTimers = store.state.timers.filter(\.isRunning).map { timer -> JSONValue in
            .object([
                "id": .string(timer.id.uuidString),
                "name": .string(timer.name),
                "remainingSeconds": .int(Int(timer.remaining(at: now).rounded()))
            ])
        }
        var mediaObj: JSONValue = .null
        if let track = store.media.track {
            mediaObj = .object([
                "title": .string(track.title),
                "author": .string(track.author),
                "paused": .bool(track.paused),
                "position": .double(track.position)
            ])
        }
        return MCPCatalog.toolResult(json: .object([
            "version": .string(LegalDocuments.configuration.version),
            "focus": .object([
                "phase": .string(focus.phase.title),
                "running": .bool(focus.clock.isRunning),
                "remainingSeconds": .int(Int(focus.clock.remaining(at: now).rounded())),
                "task": .string(focus.task),
                "sound": .string(store.state.preferences.focusSound.rawValue),
                "completedSessions": .int(focus.history.count)
            ]),
            "eyeBreak": eyeBreakPayload(),
            "runningTimers": .array(runningTimers),
            "nowPlaying": mediaObj,
            "battery": store.system.battery.map { .int($0) } ?? .null,
            "charging": .bool(store.system.charging),
            "openTasks": .int(store.state.checklist.filter { !$0.done }.count),
            "shelfCount": .int(store.state.shelf.count),
            "notesCharacters": .int(store.state.notes.count)
        ]))
    }

    private func toolFocus(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = args["action"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: action", isError: true)
        }
        if let task = args["task"]?.stringValue {
            store.state.focus.task = task
        }
        if let soundRaw = args["sound"]?.stringValue {
            guard let sound = FocusSound(rawValue: soundRaw) else {
                return MCPCatalog.toolResult(text: "Unknown focus sound: \(soundRaw)", isError: true)
            }
            store.state.preferences.focusSound = sound
        }
        switch action {
        case "status":
            if args["task"] != nil || args["sound"] != nil { store.changed() }
        case "start":
            if !store.state.focus.clock.isRunning { store.focusAction("toggle") } else { store.changed() }
        case "pause":
            if store.state.focus.clock.isRunning { store.focusAction("toggle") } else { store.changed() }
        case "toggle", "skip", "restart", "reset":
            store.focusAction(action)
        default:
            return MCPCatalog.toolResult(text: "Unknown focus action: \(action)", isError: true)
        }
        let now = Date()
        return MCPCatalog.toolResult(json: .object([
            "phase": .string(store.state.focus.phase.title),
            "running": .bool(store.state.focus.clock.isRunning),
            "remainingSeconds": .int(Int(store.state.focus.clock.remaining(at: now).rounded())),
            "task": .string(store.state.focus.task),
            "sound": .string(store.state.preferences.focusSound.rawValue)
        ]))
    }

    private func toolTimer(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = args["action"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: action", isError: true)
        }
        let now = Date()
        switch action {
        case "list":
            let items = store.state.timers.map { t -> JSONValue in
                .object([
                    "id": .string(t.id.uuidString),
                    "name": .string(t.name),
                    "running": .bool(t.isRunning),
                    "completed": .bool(t.completed),
                    "remainingSeconds": .int(Int(t.remaining(at: now).rounded()))
                ])
            }
            return MCPCatalog.toolResult(json: .object(["timers": .array(items)]))
        case "start":
            guard let minutes = args["minutes"]?.doubleValue, minutes > 0, minutes <= 1440 else {
                return MCPCatalog.toolResult(text: "Provide 'minutes' between 0.1 and 1440.", isError: true)
            }
            let name = args["name"]?.stringValue ?? "Timer"
            store.addTimer(name: name, minutes: minutes)
            let created = store.state.timers.last
            return MCPCatalog.toolResult(json: .object([
                "id": .string(created?.id.uuidString ?? ""),
                "name": .string(created?.name ?? name),
                "minutes": .double(minutes)
            ]))
        case "toggle":
            guard let idText = args["id"]?.stringValue, let id = UUID(uuidString: idText) else {
                return MCPCatalog.toolResult(text: "Provide a valid timer UUID in 'id'.", isError: true)
            }
            store.toggleTimer(id)
            return MCPCatalog.toolResult(text: "Toggled timer \(idText).")
        case "delete":
            guard let idText = args["id"]?.stringValue, let id = UUID(uuidString: idText) else {
                return MCPCatalog.toolResult(text: "Provide a valid timer UUID in 'id'.", isError: true)
            }
            store.deleteTimer(id)
            return MCPCatalog.toolResult(text: "Deleted timer \(idText).")
        default:
            return MCPCatalog.toolResult(text: "Unknown timer action: \(action)", isError: true)
        }
    }

    private func toolEyeBreak(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = args["action"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: action", isError: true)
        }
        switch action {
        case "status": break
        case "enable":
            store.state.preferences.eyeBreak.enabled = true
            store.eyeBreak.reset(at: Date(), config: store.state.preferences.eyeBreak)
            store.changed()
        case "disable":
            store.state.preferences.eyeBreak.enabled = false
            store.eyeBreak.reset(at: Date(), config: store.state.preferences.eyeBreak)
            store.changed()
        case "take_now":
            store.startEyeBreakNow()
        case "snooze":
            store.snoozeEyeBreak(minutes: args["minutes"]?.intValue ?? 5)
        case "skip":
            store.skipEyeBreak()
        case "pause":
            store.toggleEyeBreakPause()
        default:
            return MCPCatalog.toolResult(text: "Unknown eye break action: \(action)", isError: true)
        }
        return MCPCatalog.toolResult(json: eyeBreakPayload())
    }

    private func eyeBreakPayload() -> JSONValue {
        let stateLabel: String
        switch store.eyeBreak.state {
        case .disabled: stateLabel = "disabled"
        case .counting: stateLabel = "counting"
        case .warning: stateLabel = "warning"
        case .onBreak: stateLabel = "on_break"
        case .paused(let reason, _): stateLabel = "paused:\(reason.rawValue)"
        }
        return .object([
            "enabled": .bool(store.state.preferences.eyeBreak.enabled),
            "state": .string(stateLabel),
            "remainingSeconds": .int(Int(store.eyeBreak.remainingSeconds.rounded())),
            "completedToday": .int(store.eyeBreak.completedToday),
            "skippedToday": .int(store.eyeBreak.skippedToday),
            "intervalMinutes": .int(store.state.preferences.eyeBreak.intervalMinutes),
            "breakSeconds": .int(store.state.preferences.eyeBreak.breakSeconds)
        ])
    }

    private func toolNotes(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = args["action"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: action", isError: true)
        }
        switch action {
        case "get":
            return MCPCatalog.toolResult(json: .object(["notes": .string(store.state.notes)]))
        case "append":
            guard let text = args["text"]?.stringValue else {
                return MCPCatalog.toolResult(text: "Missing required argument: text", isError: true)
            }
            if store.state.notes.isEmpty { store.state.notes = text }
            else { store.state.notes += (store.state.notes.hasSuffix("\n") ? "" : "\n") + text }
            store.changed()
            return MCPCatalog.toolResult(json: .object(["notes": .string(store.state.notes)]))
        case "set":
            guard let text = args["text"]?.stringValue else {
                return MCPCatalog.toolResult(text: "Missing required argument: text", isError: true)
            }
            store.state.notes = text
            store.changed()
            return MCPCatalog.toolResult(json: .object(["notes": .string(store.state.notes)]))
        default:
            return MCPCatalog.toolResult(text: "Unknown notes action: \(action)", isError: true)
        }
    }

    private func toolTasks(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = args["action"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: action", isError: true)
        }
        let iso = ISO8601DateFormatter()
        switch action {
        case "list":
            let items = store.state.checklist.map { item -> JSONValue in
                .object([
                    "id": .string(item.id.uuidString),
                    "title": .string(item.title),
                    "done": .bool(item.done),
                    "dueAt": item.dueAt.map { .string(iso.string(from: $0)) } ?? .null
                ])
            }
            return MCPCatalog.toolResult(json: .object(["tasks": .array(items)]))
        case "add":
            guard let title = args["title"]?.stringValue, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return MCPCatalog.toolResult(text: "Missing required argument: title", isError: true)
            }
            store.addTask(title)
            guard let created = store.state.checklist.last else {
                return MCPCatalog.toolResult(text: "Failed to add task.", isError: true)
            }
            return MCPCatalog.toolResult(json: .object([
                "id": .string(created.id.uuidString),
                "title": .string(created.title),
                "dueAt": created.dueAt.map { .string(iso.string(from: $0)) } ?? .null
            ]))
        case "toggle":
            guard let idText = args["id"]?.stringValue, let id = UUID(uuidString: idText),
                  let index = store.state.checklist.firstIndex(where: { $0.id == id }) else {
                return MCPCatalog.toolResult(text: "Task not found.", isError: true)
            }
            store.state.checklist[index].done.toggle()
            store.changed()
            return MCPCatalog.toolResult(json: .object([
                "id": .string(idText),
                "done": .bool(store.state.checklist[index].done)
            ]))
        case "delete":
            guard let idText = args["id"]?.stringValue, let id = UUID(uuidString: idText) else {
                return MCPCatalog.toolResult(text: "Provide a valid task UUID in 'id'.", isError: true)
            }
            store.state.checklist.removeAll { $0.id == id }
            store.changed()
            return MCPCatalog.toolResult(text: "Deleted task \(idText).")
        case "clear_completed":
            let removed = store.state.checklist.filter(\.done).count
            store.state.checklist.removeAll(where: \.done)
            store.changed()
            return MCPCatalog.toolResult(text: "Cleared \(removed) completed tasks.")
        default:
            return MCPCatalog.toolResult(text: "Unknown tasks action: \(action)", isError: true)
        }
    }

    private func toolShelf(_ args: [String: JSONValue]) -> JSONValue {
        guard let action = args["action"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: action", isError: true)
        }
        switch action {
        case "list":
            let items = store.state.shelf.map { item -> JSONValue in
                let url = store.shelfFile(item)
                return .object([
                    "id": .string(item.id.uuidString),
                    "filename": .string(item.filename),
                    "path": .string(url.path),
                    "bytes": .int(Int(LocalFileTools.fileSize(at: url)))
                ])
            }
            return MCPCatalog.toolResult(json: .object(["items": .array(items)]))
        case "add":
            guard let rawPath = args["path"]?.stringValue, !rawPath.isEmpty else {
                return MCPCatalog.toolResult(text: "Missing required argument: path", isError: true)
            }
            let source = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: source.path) else {
                return MCPCatalog.toolResult(text: "File not found: \(source.path)", isError: true)
            }
            let id = UUID()
            let storedName = "\(id.uuidString)-\(source.lastPathComponent)"
            let dest = store.shelfURL.appendingPathComponent(storedName)
            do {
                try FileManager.default.createDirectory(at: store.shelfURL, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: source, to: dest)
                store.state.shelf.append(ShelfItem(id: id, filename: source.lastPathComponent, storedName: storedName))
                store.changed()
                return MCPCatalog.toolResult(json: .object([
                    "id": .string(id.uuidString),
                    "filename": .string(source.lastPathComponent),
                    "path": .string(dest.path)
                ]))
            } catch {
                return MCPCatalog.toolResult(text: error.localizedDescription, isError: true)
            }
        case "remove":
            guard let idText = args["id"]?.stringValue, let id = UUID(uuidString: idText),
                  let item = store.state.shelf.first(where: { $0.id == id }) else {
                return MCPCatalog.toolResult(text: "Shelf item not found.", isError: true)
            }
            store.removeShelfItem(item)
            return MCPCatalog.toolResult(text: "Removed \(item.filename) from shelf.")
        default:
            return MCPCatalog.toolResult(text: "Unknown shelf action: \(action)", isError: true)
        }
    }

    private func toolClipboard(_ args: [String: JSONValue]) -> JSONValue {
        guard store.state.preferences.mcpAllowClipboard else {
            return MCPCatalog.toolResult(text: "Clipboard access for MCP is off. Enable 'Allow MCP tools to read clipboard history' in Dyno Settings → Local MCP Server.", isError: true)
        }
        guard store.state.preferences.launcher.clipboardEnabled else {
            return MCPCatalog.toolResult(text: "Clipboard history is turned off in Dyno Launcher settings.", isError: true)
        }
        let query = args["query"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let limit = min(25, max(1, args["limit"]?.intValue ?? 10))
        let iso = ISO8601DateFormatter()
        let entries = launcher.clipboard.timeline.entries.filter { entry in
            query.isEmpty || entry.text.localizedCaseInsensitiveContains(query) || entry.label.localizedCaseInsensitiveContains(query)
        }.prefix(limit)
        let payload = entries.map { entry -> JSONValue in
            .object([
                "id": .string(entry.id.uuidString),
                "kind": .string(entry.kind.rawValue),
                "pinned": .bool(entry.pinned),
                "copiedAt": .string(iso.string(from: entry.copiedAt)),
                "source": .string(entry.source?.name ?? ""),
                "text": .string(String(entry.text.prefix(4000)))
            ])
        }
        return MCPCatalog.toolResult(json: .object(["entries": .array(payload)]))
    }

    private func toolNotify(_ args: [String: JSONValue]) -> JSONValue {
        guard let message = args["message"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty else {
            return MCPCatalog.toolResult(text: "Missing required argument: message", isError: true)
        }
        let clipped = String(message.prefix(240))
        store.showToast(clipped)
        launcher.controller.show(notice: clipped)
        return MCPCatalog.toolResult(text: "Displayed notice: \(clipped)")
    }
}
