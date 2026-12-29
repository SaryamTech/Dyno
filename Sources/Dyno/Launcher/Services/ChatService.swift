import DynoCore
import Security
import SwiftUI

/// API keys, one per service, in the login keychain.
enum KeyStore {
    // Development and test runs must not see the key of the installed app.
    private static let service = "Dyno AI" + (DynoFolders.override == nil ? "" : " (development)")
    private static func query(_ account: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account] }
    static func read(_ account: String) -> String {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query(account).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &result)
        return status == errSecSuccess ? (result as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "" : ""
    }
    static func exists(_ account: String) -> Bool { SecItemCopyMatching(query(account) as CFDictionary, nil) == errSecSuccess }
    static func write(_ key: String, _ account: String) throws {
        SecItemDelete(query(account) as CFDictionary)
        guard !key.isEmpty else { return }
        let status = SecItemAdd(query(account).merging([kSecValueData as String: Data(key.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly, kSecAttrLabel as String: service]) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw DynoError("The key could not be saved in Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? "\(status)")") }
    }
}

@MainActor final class Conversation: ObservableObject, Identifiable {
    let id = UUID()
    @Published var messages: [ChatMessage] = []
    @Published var reply = ""
    @Published var problem: String?
    @Published var working = false
    /// A question not sent yet. It is kept here, so that leaving the page does not lose it.
    @Published var draft = ""
    var title: String { messages.first?.text ?? "New question" }
}

/// Talks to the one service the user chose. Conversations live in memory until Dyno quits.
@MainActor final class ChatService: NSObject, URLSessionTaskDelegate {
    private(set) var conversations: [Conversation] = []
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    private static let system = "You are the assistant inside Dyno, a small launcher window on a Mac. Answer briefly and directly. Use Markdown only where it helps."

    /// A redirect could carry the key and the question to another server, so none is followed.
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }

    private func connection(_ settings: ChatSettings) throws -> (service: ChatProvider, address: String, key: String, model: String) {
        guard let service = settings.service else { throw DynoError("Choose an AI service in Launcher settings first.") }
        let key = service.needsKey || KeyStore.exists(service.rawValue) ? KeyStore.read(service.rawValue) : ""
        if service.needsKey, key.isEmpty { throw DynoError("Add your \(service.title) API key in Launcher settings first.") }
        return (service, settings.address(for: service), key, settings.model(for: service))
    }

    func models(_ settings: ChatSettings) async throws -> [String] {
        let (service, address, key, _) = try connection(settings)
        let (data, response) = try await session.data(for: ChatProtocol.models(service, address: address, key: key))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw DynoError(ChatProtocol.failure(status: status, body: data)) }
        return ChatProtocol.modelNames(from: data)
    }
    /// Streams an answer. `piece` is called on the main thread for every part.
    func answer(_ messages: [ChatMessage], settings: ChatSettings, system: String? = nil, piece: (String) -> Void) async throws {
        let (service, address, key, model) = try connection(settings)
        let request = try ChatProtocol.chat(service, address: address, key: key, model: model, system: system ?? Self.system, messages: messages)
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = Data()
            for try await byte in bytes { body.append(byte); if body.count > 20000 { break } }
            throw DynoError(ChatProtocol.failure(status: status, body: body))
        }
        var received = false
        for try await line in bytes.lines {
            switch ChatProtocol.event(from: line) {
            case .text(let text): received = true; piece(text)
            case .finished: if received { return }
            case .stopped(let reason), .failed(let reason): throw DynoError(reason)
            case nil: break
            }
        }
        try Task.checkCancellation()
        if !received { throw DynoError("The service sent an empty answer.") }
    }

    func send(_ text: String, in conversation: Conversation, settings: ChatSettings) {
        guard !conversation.working else { return }
        conversation.messages.append(ChatMessage(role: .user, text: text))
        conversation.problem = nil
        conversation.reply = ""
        conversation.working = true
        if !conversations.contains(where: { $0 === conversation }) { conversations.insert(conversation, at: 0); conversations = Array(conversations.prefix(20)) }
        tasks[conversation.id] = Task {
            // Laying out Markdown for every word would keep the main thread busy, so the view follows a few times a second.
            let redraw = Throttle(.milliseconds(50))
            var reply = ""
            do { try await answer(conversation.messages, settings: settings) { reply += $0; redraw { conversation.reply = reply } } }
            catch is CancellationError {} catch let error as URLError where error.code == .cancelled {}
            catch { conversation.problem = error.localizedDescription }
            redraw.flush()
            if !reply.isEmpty { conversation.messages.append(ChatMessage(role: .assistant, text: reply)) }
            // A question without an answer is not part of the conversation the next time.
            else if conversation.messages.last?.role == .user, conversation.problem == nil { conversation.messages.removeLast() }
            conversation.reply = ""
            conversation.working = false
            tasks[conversation.id] = nil
        }
    }
    func retry(_ conversation: Conversation, settings: ChatSettings) {
        guard let last = conversation.messages.popLast() else { return }
        send(last.text, in: conversation, settings: settings)
    }
    func stop(_ conversation: Conversation) { tasks[conversation.id]?.cancel() }
    func forget(_ conversation: Conversation) { stop(conversation); conversations.removeAll { $0 === conversation } }

    // MARK: Pages and commands

    func open(_ existing: Conversation? = nil, asking text: String = "", _ services: LauncherServices) {
        guard services.preferences.chat.service != nil else { services.openSettings(.ai); return }
        let conversation = existing ?? Conversation()
        if !text.isEmpty { send(text, in: conversation, settings: services.preferences.chat) }
        services.model.push("Ask", view: ChatPage(conversation: conversation, services: services))
    }
    func edit(_ existing: AICommand?, _ services: LauncherServices) {
        services.model.push(existing == nil ? "New AI command" : "Edit AI command", form: FormModel([
            FormField(id: "name", kind: .line, label: "Name", value: existing?.name ?? "", placeholder: "Make it shorter"),
            FormField(id: "prompt", kind: .text, label: "Instruction", value: existing?.prompt ?? "Rewrite this text so that it is half as long.\n\n{selection}", help: "{selection} is the text selected in the app in front, {clipboard} what you copied last. {argument name=\"Language\"} asks."),
            FormField(id: "output", kind: .choice([("Show in the launcher", "show"), ("Replace the selected text", "paste"), ("Copy", "copy")]), label: "Answer", value: (existing?.output ?? .show).rawValue)
        ], button: "Save") { values in
            let name = (values["name"] ?? "").trimmingCharacters(in: .whitespaces), prompt = values["prompt"] ?? ""
            guard !name.isEmpty, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DynoError("An AI command needs a name and an instruction.") }
            let command = AICommand(id: existing?.id ?? UUID(), name: name, prompt: prompt, output: .init(rawValue: values["output"] ?? "") ?? .show)
            services.library.edit { $0.aiCommands.removeAll { $0.id == command.id }; $0.aiCommands.append(command) }
            services.model.pop()
        })
    }
    private func run(_ command: AICommand, _ values: [String: String], _ services: LauncherServices) async throws {
        // Reading the selection needs the other app, so it happens while the launcher is closed.
        let prompt = try await services.fill(command.prompt, values).text
        guard command.output != .show else { services.controller.show(fresh: true); open(asking: prompt, services); return }
        services.controller.show(notice: "\(command.name)…")
        var result = ""
        try await answer([ChatMessage(role: .user, text: prompt)], settings: services.preferences.chat, system: "Follow the instruction exactly. Reply with the result only, without comments, quotation marks or Markdown.") { result += $0 }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if command.output == .paste { try await services.output.paste(result) } else { services.output.copy(result); services.controller.show(notice: "\(command.name): copied.") }
    }
    func entry(for command: AICommand, _ services: LauncherServices) -> CatalogEntry {
        let arguments = PlaceholderText(command.prompt).arguments
        return services.command("ai:\(command.id.uuidString)", command.name, .symbol("sparkles"), kind: "AI", keywords: ["ai", "ask"]) {
            let ready = services.preferences.chat.service != nil
            return [
                LauncherAction("Run", "sparkles", after: ready && arguments.isEmpty ? .close : .stay) {
                    if !ready { services.openSettings(.ai) }
                    else if arguments.isEmpty { try await self.run(command, [:], services) }
                    else { services.ask(command.name, arguments, button: "Run") { try await self.run(command, $0, services) } }
                },
                LauncherAction("Edit…", "pencil", shortcut: .command(Key.e), after: .stay) { self.edit(command, services) },
                LauncherAction("Delete…", "trash", confirmation: .init(title: "Delete “\(command.name)”?", detail: "The AI command is removed from this Mac and from your sync folder.", button: "Delete"), after: .reload) { services.library.edit { $0.remove(aiCommand: command.id) } }
            ]
        }
    }
}

@MainActor final class AskSource: LauncherSource {
    private unowned let services: LauncherServices
    var changed: (() -> Void)?
    init(services: LauncherServices) { self.services = services }
    var prompt: String { "Ask a question" }
    func sections(for query: String) -> [LauncherSection] {
        let settings = services.preferences.chat
        guard let service = settings.service else { return [] }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines), search = SearchQuery(text)
        var ask: [LauncherItem] = []
        if !text.isEmpty { ask = [LauncherItem(id: "ask", icon: .symbol("bubble.left.and.text.bubble.right"), title: text, kind: settings.model(for: service)) { [services] in [LauncherAction("Ask", "arrow.up.circle", after: .stay) { services.chat.open(asking: text, services); services.model.query = "" }] }] }
        let commands = services.library.library.aiCommands.filter { search.isEmpty || search.score(SearchText($0.name)).map { $0 > 0.4 } ?? false }.map { services.chat.entry(for: $0, services).item }
        let talks = services.chat.conversations.filter { talk in search.isEmpty || talk.messages.contains { $0.text.localizedCaseInsensitiveContains(text) } }.map { talk in
            LauncherItem(id: "talk:\(talk.id.uuidString)", icon: .symbol("text.bubble"), title: talk.title, kind: "\((talk.messages.count + 1) / 2) questions") { [services] in
                [LauncherAction("Continue", "text.bubble", after: .stay) { services.chat.open(talk, services) }, LauncherAction("Forget", "trash", after: .reload) { services.chat.forget(talk) }]
            }
        }
        return [LauncherSection(title: "Ask", items: ask), LauncherSection(title: "Conversations until Dyno quits", items: talks), LauncherSection(title: "Quick actions on selected text", items: commands)]
    }
    func empty(for query: String) -> LauncherEmpty {
        LauncherEmpty(symbol: "bubble.left.and.text.bubble.right", title: "Ask with your own AI service", detail: "Use your own API key from Anthropic or an OpenAI-compatible service, or a model running on this Mac. Questions go straight to that service. Dyno has no server in between.", action: LauncherAction("Set up", "key", after: .stay) { [services] in services.openSettings(.ai) })
    }
}

private struct ChatPage: View {
    @ObservedObject var conversation: Conversation
    let services: LauncherServices
    @FocusState private var focused: Bool
    @Environment(\.dynoAccent) private var accent
    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(conversation.messages.enumerated()), id: \.offset) { _, message in
                            if message.role == .user {
                                HStack(alignment: .top, spacing: 10) {
                                    Capsule().fill(accent.color).frame(width: 3)
                                    Text(message.text).fontWeight(.medium).textSelection(.enabled).lineLimit(12)
                                }.fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine).accessibilityLabel("You: \(message.text)")
                            } else { MarkdownText(message.text) }
                        }
                        if conversation.working { if conversation.reply.isEmpty { ProgressView().controlSize(.small).accessibilityLabel("Waiting for the answer") } else { MarkdownText(conversation.reply) } }
                        if let problem = conversation.problem {
                            HStack { Label(problem, systemImage: "exclamationmark.circle"); Spacer(); Button("Try again") { services.chat.retry(conversation, settings: services.preferences.chat) } }.foregroundStyle(accent.color)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.font(.system(size: 13.5)).padding(22)
                }
                .onChange(of: conversation.reply) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: conversation.messages.count) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            }
            HStack(spacing: 10) {
                TextField("Ask a follow-up", text: $conversation.draft, prompt: Text(verbatim: "")).focused($focused).onSubmit(send).modifier(FieldFrame(focused: focused, prompt: conversation.draft.isEmpty ? "Ask a follow-up" : ""))
                if conversation.working { Button("Stop") { services.chat.stop(conversation) }.keyboardShortcut(".", modifiers: .command) }
                else if let answer = conversation.messages.last(where: { $0.role == .assistant })?.text {
                    Button("Copy") { services.output.copy(answer); services.model.report("Copied.") }.keyboardShortcut("c", modifiers: [.command, .shift]).help("Copy the last answer (Shift-Command-C)")
                    Button("Paste") { services.model.hide(); Task { do { try await services.output.paste(answer) } catch { services.model.report(error.localizedDescription) } } }.keyboardShortcut(.return, modifiers: .command).help("Paste into the app in front (Command-Return)")
                }
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }.onAppear { focused = true }
    }
    private func send() {
        let text = conversation.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !conversation.working else { return }
        conversation.draft = ""
        services.chat.send(text, in: conversation, settings: services.preferences.chat)
    }
}
