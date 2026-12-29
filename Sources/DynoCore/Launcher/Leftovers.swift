import Foundation

/// Decides which files in the user's Library belong to an app that is being removed. It would rather miss a file than take one from another app.
public struct Leftovers: Sendable {
    public static let folders = [
        "Application Support", "Caches", "Preferences", "Logs", "Containers", "Group Containers", "Saved Application State", "HTTPStorages", "WebKit", "LaunchAgents", "Application Scripts", "Cookies"
    ]
    private let bundle: String
    private let name: String
    public init(bundle: String, name: String) { self.bundle = bundle.lowercased(); self.name = name.lowercased() }

    public func includes(_ file: String, in folder: String) -> Bool {
        let file = file.lowercased()
        // Without a proper reverse-domain identifier there is nothing safe to match.
        guard bundle.split(separator: ".").count >= 2 else { return false }
        if file == bundle || file.hasPrefix(bundle + ".") { return true }
        // Shared containers carry a team or “group” prefix in front of the identifier.
        if folder == "Group Containers" || folder == "Application Scripts" { return file.hasSuffix("." + bundle) || file.contains("." + bundle + ".") }
        return ["Application Support", "Caches", "Logs"].contains(folder) && name.count >= 4 && file == name
    }
    /// Apps that must never be offered: part of macOS, or Dyno itself.
    public static func isProtected(path: String, bundle: String?, own: String?) -> Bool {
        path.hasPrefix("/System/") || path.hasPrefix("/Library/Apple/") || bundle == own || bundle?.hasPrefix("com.apple.") == true && !path.hasPrefix("/Applications/")
    }
}
