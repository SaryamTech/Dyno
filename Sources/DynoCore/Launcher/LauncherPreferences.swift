import Foundation

/// One extension the user added, and the exact code they agreed to run.
public struct ExtensionGrant: Codable, Equatable, Identifiable, Sendable {
    public var folder: String
    public var digest: String
    public var settings: [String: String]
    public var id: String { folder }
    public init(folder: String, digest: String, settings: [String: String] = [:]) { self.folder = folder; self.digest = digest; self.settings = settings }
}

/// Launcher settings of this Mac. Every field has a default, and a damaged one falls back to it.
public struct LauncherPreferences: Codable, Equatable, Sendable {
    /// Spotlight's own keys. Dyno takes them over while it runs, unless the user switches that off.
    public static let defaultShortcut = KeyCombination(key: 49, modifiers: .command)
    /// For people who want to keep Command-Space for Spotlight. It was the default until the settings had an edition.
    public static let otherShortcut = KeyCombination(key: 49, modifiers: [.option, .shift])
    private static let currentEdition = 2
    /// Tells the old default from the same keys chosen on purpose.
    public private(set) var edition = Self.currentEdition
    public var shortcut = Self.defaultShortcut
    public var shortcutEnabled = true
    /// While Dyno runs, Spotlight does not answer to the launcher's shortcut.
    public var quietSpotlight = true
    public var clipboardEnabled = false
    public var clipboardPaused = false
    public var clipboardPolicy = ClipboardPolicy()
    /// Kept apart from the island's older tab list, so that Dyno 1.0 can still read this file.
    public var hideClipboardTab = false
    public var expandSnippets = false
    public var windowGap = 0
    public var chat = ChatSettings()
    public var dictationLanguage = ""
    public var scriptsFolder: String?
    /// Digests of the script contents the user agreed to run, by path.
    public var approvedScripts: [String: String] = [:]
    public var screenshotsFolder: String?
    public var syncFolder: String?
    /// Names this Mac's own file in the sync folder.
    public var syncIdentity = UUID().uuidString
    public var extensionsEnabled = false
    public var extensions: [ExtensionGrant] = []

    /// The one switch most people need: Command-Space opens the launcher and Spotlight does not answer to it.
    public var replacesSpotlight: Bool {
        get { shortcutEnabled && quietSpotlight && shortcut == Self.defaultShortcut }
        set {
            shortcut = newValue ? Self.defaultShortcut : Self.otherShortcut
            shortcutEnabled = true
            quietSpotlight = true
        }
    }

    public init() {}
    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value { (try? values.decodeIfPresent(Value.self, forKey: key)) ?? fallback }
        shortcut = read(.shortcut, shortcut)
        if read(.edition, 1) < 2, shortcut == Self.otherShortcut { shortcut = Self.defaultShortcut }
        shortcutEnabled = read(.shortcutEnabled, true)
        quietSpotlight = read(.quietSpotlight, true)
        clipboardEnabled = read(.clipboardEnabled, false)
        clipboardPaused = read(.clipboardPaused, false)
        clipboardPolicy = read(.clipboardPolicy, clipboardPolicy)
        hideClipboardTab = read(.hideClipboardTab, false)
        expandSnippets = read(.expandSnippets, false)
        windowGap = min(40, max(0, read(.windowGap, 0)))
        chat = read(.chat, chat)
        dictationLanguage = read(.dictationLanguage, "")
        scriptsFolder = read(.scriptsFolder, String?.none)
        approvedScripts = read(.approvedScripts, [:])
        screenshotsFolder = read(.screenshotsFolder, String?.none)
        syncFolder = read(.syncFolder, String?.none)
        syncIdentity = read(.syncIdentity, syncIdentity)
        extensionsEnabled = read(.extensionsEnabled, false)
        extensions = read(.extensions, [])
    }
}
