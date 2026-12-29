import Foundation

public enum ChatProvider: String, Codable, CaseIterable, Sendable {
    case anthropic, openAI, local
    public var title: String {
        switch self { case .anthropic: return "Anthropic"; case .openAI: return "OpenAI-compatible"; case .local: return "On this Mac or network" }
    }
    public var defaultAddress: String {
        switch self { case .anthropic: return "https://api.anthropic.com"; case .openAI: return "https://api.openai.com/v1"; case .local: return "http://localhost:11434/v1" }
    }
    public var defaultModel: String { self == .anthropic ? "claude-opus-5-5" : "" }
    public var needsKey: Bool { self != .local }
}

public struct ChatSettings: Codable, Equatable, Sendable {
    /// Nothing is sent anywhere until the user has chosen a service.
    public var service: ChatProvider?
    public var addresses: [String: String] = [:]
    public var models: [String: String] = [:]
    public init() {}
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        service = try? values.decode(ChatProvider.self, forKey: .service)
        addresses = try values.value(.addresses, or: [:])
        models = try values.value(.models, or: [:])
    }
    public func address(for service: ChatProvider) -> String { addresses[service.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? service.defaultAddress }
    public func model(for service: ChatProvider) -> String { models[service.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? service.defaultModel }
}

public struct ChatMessage: Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable { case user, assistant }
    public var role: Role
    public var text: String
    public init(role: Role, text: String) { self.role = role; self.text = text }
}

public enum ChatError: LocalizedError, Equatable {
    case address, insecure, noModel, message(String)
    public var errorDescription: String? {
        switch self {
        case .address: return "The server address is not valid."
        case .insecure: return "Plain http is only allowed for a server on this Mac or your local network. Use https."
        case .noModel: return "Choose a model in Launcher settings first."
        case .message(let text): return text
        }
    }
}

public enum ChatProtocol {
    private static let anthropicVersion = "2026-10-21"
    /// Models whose safety checks can decline a request and that accept another model as a stand-in.
    private static let modelsWithStandIn: Set<String> = ["claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5", "claude-fable-5-2", "claude-fable-5-1"]

    public static func isLocal(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host == "::1" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard parts.count == 4, host.split(separator: ".").count == 4 else { return false }
        return parts[0] == 127 || parts[0] == 10 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    private static func request(_ path: String, _ service: ChatProvider, address: String, key: String) throws -> URLRequest {
        var base = address.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + path), let host = url.host, let scheme = url.scheme?.lowercased(), url.user == nil else { throw ChatError.address }
        guard scheme == "https" || (scheme == "http" && isLocal(host)) else { throw scheme == "http" ? ChatError.insecure : ChatError.address }
        var request = URLRequest(url: url, timeoutInterval: 120)
        if service == .anthropic {
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
            request.setValue(key, forHTTPHeaderField: "x-api-key")
        } else if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    public static func models(_ service: ChatProvider, address: String, key: String) throws -> URLRequest {
        try request(service == .anthropic ? "/v1/models?limit=100" : "/models", service, address: address, key: key)
    }
    public static func modelNames(from data: Data) -> [String] {
        struct List: Decodable { struct Model: Decodable { var id: String }; var data: [Model] }
        return (try? JSONDecoder().decode(List.self, from: data))?.data.map(\.id) ?? []
    }

    public static func chat(_ service: ChatProvider, address: String, key: String, model: String, system: String, messages: [ChatMessage]) throws -> URLRequest {
        guard !model.isEmpty else { throw ChatError.noModel }
        var request = try request(service == .anthropic ? "/v1/messages" : "/chat/completions", service, address: address, key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var turns = messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        var body: [String: Any] = ["model": model, "stream": true]
        if service == .anthropic {
            body["max_tokens"] = 16000
            if !system.isEmpty { body["system"] = system }
            if modelsWithStandIn.contains(model) {
                body["fallbacks"] = "default"
                request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            }
        } else if !system.isEmpty { turns.insert(["role": "system", "content": system], at: 0) }
        body["messages"] = turns
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        return request
    }

    public enum Event: Equatable, Sendable { case text(String), finished, stopped(String), failed(String) }

    /// Reads one line of the reply stream. Both formats send JSON after `data:`.
    public static func event(from line: String) -> Event? {
        guard line.hasPrefix("data:") else { return nil }
        let text = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if text == "[DONE]" { return .finished }
        guard let json = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return nil }
        if json["error"] != nil { return .failed(errorMessage(json) ?? "The service reported an error.") }
        if let choice = (json["choices"] as? [[String: Any]])?.first {
            if let piece = (choice["delta"] as? [String: Any])?["content"] as? String, !piece.isEmpty { return .text(piece) }
            return (choice["finish_reason"] as? String).flatMap(ending)
        }
        let delta = json["delta"] as? [String: Any]
        switch json["type"] as? String {
        case "content_block_delta": return (delta?["text"] as? String).map { .text($0) }
        case "message_delta": return (delta?["stop_reason"] as? String).flatMap(ending)
        case "message_stop": return .finished
        default: return nil
        }
    }
    private static func ending(_ reason: String) -> Event? {
        switch reason {
        case "max_tokens", "length": return .stopped("The answer was cut off at the length limit.")
        case "refusal", "content_filter": return .stopped("The model declined to answer this.")
        default: return nil
        }
    }
    private static func errorMessage(_ json: [String: Any]) -> String? {
        (json["error"] as? [String: Any])?["message"] as? String ?? json["error"] as? String
    }
    /// A sentence for a failed request. The server's own words are kept when it sent any.
    public static func failure(status: Int, body: Data) -> String {
        let detail = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any]).flatMap(errorMessage)
        switch status {
        case 401, 403: return "The API key was not accepted." + (detail.map { " \($0)" } ?? "")
        case 404: return detail ?? "The server does not know this address or model."
        case 429: return "Too many requests right now, or no credit left." + (detail.map { " \($0)" } ?? "")
        case 529: return "The service is overloaded. Try again shortly."
        default: return detail ?? "The server answered with error \(status)."
        }
    }
}
