import Foundation

/// The part of an extension's `package.json` that Dyno understands.
public struct ExtensionManifest: Equatable, Sendable {
    public struct Setting: Equatable, Sendable {
        public enum Kind: String, Sendable { case textfield, password, checkbox, dropdown }
        public struct Choice: Equatable, Sendable { public var title, value: String }
        public var name, title, summary: String
        public var kind: Kind
        public var required: Bool
        public var fallback: String
        public var choices: [Choice]
    }
    public struct Argument: Equatable, Sendable { public var name, placeholder: String; public var required, secret: Bool }
    public struct Command: Equatable, Sendable {
        public var name, title, summary: String
        /// False for commands that only run and never show a page.
        public var showsPage: Bool
        public var arguments: [Argument]
        public var settings: [Setting]
    }
    public var name, title, summary, author, icon: String
    public var commands: [Command]
    public var settings: [Setting]
    /// Commands left out, with the reason.
    public var skipped: [String]

    public enum Problem: LocalizedError, Equatable {
        case unreadable, noName, noCommands
        public var errorDescription: String? {
            switch self {
            case .unreadable: return "package.json is missing or is not valid JSON."
            case .noName: return "package.json has no usable name."
            case .noCommands: return "The extension has no command that Dyno can run."
            }
        }
    }

    public init(data: Data) throws {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Problem.unreadable }
        // The name becomes a folder name, so it must be a plain word.
        guard let name = json["name"] as? String, name.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9._-]{0,99}/#) != nil else { throw Problem.noName }
        self.name = name
        title = json["title"] as? String ?? name
        summary = json["description"] as? String ?? ""
        author = json["author"] as? String ?? (json["author"] as? [String: Any])?["name"] as? String ?? ""
        icon = json["icon"] as? String ?? ""
        settings = Self.settings(json["preferences"])
        commands = []
        skipped = []
        for entry in json["commands"] as? [[String: Any]] ?? [] {
            guard let command = entry["name"] as? String, command.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9._-]{0,99}/#) != nil else { skipped.append("A command without a usable name"); continue }
            let title = entry["title"] as? String ?? command
            let mode = entry["mode"] as? String ?? "view"
            guard mode == "view" || mode == "no-view" else { skipped.append("\(title): the “\(mode)” mode is not supported"); continue }
            let arguments = (entry["arguments"] as? [[String: Any]] ?? []).compactMap { argument -> Argument? in
                guard let name = argument["name"] as? String else { return nil }
                return Argument(name: name, placeholder: argument["placeholder"] as? String ?? name, required: argument["required"] as? Bool ?? false, secret: argument["type"] as? String == "password")
            }
            commands.append(Command(name: command, title: title, summary: entry["description"] as? String ?? entry["subtitle"] as? String ?? "", showsPage: mode == "view", arguments: arguments, settings: Self.settings(entry["preferences"])))
        }
        guard !commands.isEmpty else { throw Problem.noCommands }
    }

    private static func settings(_ value: Any?) -> [Setting] {
        (value as? [[String: Any]] ?? []).compactMap { entry in
            guard let name = entry["name"] as? String else { return nil }
            let kind = Setting.Kind(rawValue: entry["type"] as? String ?? "") ?? .textfield
            let fallback = entry["default"].map { kind == .checkbox ? ($0 as? Bool == true ? "true" : "false") : "\($0)" } ?? ""
            let choices = (entry["data"] as? [[String: Any]] ?? []).compactMap { choice in (choice["value"] as? String).map { Setting.Choice(title: choice["title"] as? String ?? $0, value: $0) } }
            return Setting(name: name, title: entry["title"] as? String ?? entry["label"] as? String ?? name, summary: entry["description"] as? String ?? "", kind: kind, required: entry["required"] as? Bool ?? false, fallback: fallback, choices: choices)
        }
    }
}
