import Foundation

/// The header of a script command: comment lines such as `# @dyno.title Deploy`. Headers written for another launcher, with its name in place of `dyno`, are read as well.
public struct ScriptCommand: Equatable, Sendable {
    /// What happens with the text a script prints.
    public enum Output: Sendable { case page, lastLine, none }
    public struct Argument: Equatable, Sendable {
        public var placeholder: String
        public var optional, percentEncoded, secret: Bool
    }
    public var title: String
    public var group = "", summary = "", icon = ""
    public var output = Output.page
    public var needsConfirmation = false
    public var folder: String?
    public var arguments: [Argument] = []
    /// The program named in the first line, for files that are not marked executable.
    public var interpreter: [String] = []

    public init?(source: String) {
        var values: [String: String] = [:]
        for line in source.split(separator: "\n", maxSplits: 120, omittingEmptySubsequences: false).prefix(120) {
            guard let match = line.firstMatch(of: #/^\s*(?:#|//|--|;)\s*@[A-Za-z][A-Za-z0-9-]*\.([A-Za-z0-9]+)\s+(.+?)\s*$/#) else { continue }
            values[String(match.1).lowercased()] = String(match.2)
        }
        guard let title = values["title"], !title.isEmpty else { return nil }
        self.title = title
        group = values["packagename"] ?? ""
        summary = values["description"] ?? ""
        icon = values["icon"] ?? ""
        switch values["mode"]?.lowercased() {
        case "silent": output = .none
        case "compact", "inline": output = .lastLine
        default: output = .page
        }
        needsConfirmation = values["needsconfirmation"]?.lowercased() == "true"
        folder = values["currentdirectorypath"]
        for number in 1...3 {
            guard let text = values["argument\(number)"], let fields = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { continue }
            arguments.append(Argument(placeholder: fields["placeholder"] as? String ?? "Argument \(number)", optional: fields["optional"] as? Bool ?? false,
                                      percentEncoded: fields["percentEncoded"] as? Bool ?? false, secret: fields["type"] as? String == "password"))
        }
        if source.hasPrefix("#!"), let first = source.split(separator: "\n").first {
            interpreter = first.dropFirst(2).split(separator: " ").map(String.init)
        }
    }

    /// The last line with something in it, without terminal colours.
    public static func lastLine(of output: String) -> String {
        plain(output).split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    }
    public static func plain(_ output: String) -> String { output.replacing(#/\u{1B}\[[0-9;?]*[A-Za-z]/#, with: "") }
}
