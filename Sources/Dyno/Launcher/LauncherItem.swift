import AppKit
import DynoCore
import SwiftUI

enum LauncherIcon: Equatable {
    /// An SF Symbol.
    case symbol(String)
    /// The Finder icon of a file or app.
    case file(String)
    case image(NSImage)
    /// A picture on disk, drawn small.
    case picture(URL)
    /// An emoji or a character.
    case text(String)
    case color(Color)

    static func == (lhs: LauncherIcon, rhs: LauncherIcon) -> Bool {
        switch (lhs, rhs) {
        case (.symbol(let a), .symbol(let b)): return a == b
        case (.file(let a), .file(let b)): return a == b
        case (.image(let a), .image(let b)): return a === b
        case (.picture(let a), .picture(let b)): return a == b
        case (.text(let a), .text(let b)): return a == b
        case (.color(let a), .color(let b)): return a == b
        default: return false
        }
    }
}

struct LauncherAction: Identifiable {
    /// What the launcher does once the action has run.
    enum After { case close, stay, reload }
    struct Confirmation {
        var title, detail, button: String
        /// Something is lost or everything stops. The button is red whatever the accent.
        var destructive = true
    }

    let id = UUID()
    var title: String
    var symbol: String
    var shortcut: KeyCombination?
    var confirmation: Confirmation?
    var after = After.close
    /// Runs when the user says no to the confirmation.
    var cancelled: (@MainActor () -> Void)?
    var run: @MainActor () async throws -> Void

    init(_ title: String, _ symbol: String, shortcut: KeyCombination? = nil, confirmation: Confirmation? = nil, after: After = .close, run: @escaping @MainActor () async throws -> Void) {
        self.title = title; self.symbol = symbol; self.shortcut = shortcut; self.confirmation = confirmation; self.after = after; self.run = run
    }
}

struct LauncherDetail {
    enum Content { case text(String), code(String), markdown(String), image(NSImage), picture(URL), file(URL), none }
    var content = Content.none
    var facts: [(String, String)] = []
}

struct LauncherItem: Identifiable {
    /// Stays the same between searches. Ranking, aliases and shortcuts are stored under it.
    var id: String
    var icon: LauncherIcon
    var title: String
    var subtitle = ""
    /// What this is, for example “App”. Shown at the trailing edge and read by VoiceOver.
    var kind = ""
    var marks: [String] = []
    /// A calculator answer, drawn large.
    var answer: CalculatorAnswer?
    /// True for commands the user can give an alias, a shortcut or a favourite mark.
    var isCommand = false
    var detail: (@MainActor () -> LauncherDetail)?
    var actions: @MainActor () -> [LauncherAction]
}

struct LauncherSection: Identifiable {
    var title: String
    var items: [LauncherItem]
    /// The place in the list, set by the model. Sections and rows are named by their place, not by what they show:
    /// when the results change, the views that are there take the new ones. Building new views takes longer.
    var id = 0
}

struct LauncherEmpty {
    var symbol, title, detail: String
    var action: LauncherAction?
}

/// Turns the typed text into rows. One list view draws every source, so keys, actions and accessibility are written once.
@MainActor protocol LauncherSource: AnyObject {
    var prompt: String { get }
    /// Columns of a grid, or 1 for a list.
    var columns: Int { get }
    var showsDetail: Bool { get }
    /// Called by the source when results that arrive later are ready.
    var changed: (() -> Void)? { get set }
    var isLoading: Bool { get }
    /// The answer to the last question is still to come. Until then the list keeps the rows it has.
    var awaitsResults: Bool { get }
    /// Non-nil when the source can report whether its underlying state changed since the last reload.
    var stateStamp: Int? { get }
    func activate()
    func deactivate()
    func sections(for query: String) -> [LauncherSection]
    func empty(for query: String) -> LauncherEmpty
}

extension LauncherSource {
    var columns: Int { 1 }
    var showsDetail: Bool { false }
    var isLoading: Bool { false }
    var awaitsResults: Bool { false }
    var stateStamp: Int? { nil }
    func activate() {}
    func deactivate() {}
}

enum LauncherTab: String, CaseIterable, Identifiable {
    case all, files, clipboard, snippets, emoji, ask
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .files: return "doc"
        case .clipboard: return "doc.on.clipboard"
        case .snippets: return "text.quote"
        case .emoji: return "face.smiling"
        case .ask: return "bubble.left.and.text.bubble.right"
        }
    }
    static func visible(chatEnabled: Bool) -> [LauncherTab] {
        chatEnabled ? allCases : allCases.filter { $0 != .ask }
    }
}

/// A page on top of the tabs: another list, or a view of its own such as a form.
struct LauncherPage: Identifiable {
    enum Content { case list(LauncherSource), form(FormModel), view(AnyView) }
    let id = UUID()
    var title: String
    var content: Content
    var query = ""
    /// Actions of a page that is not a list, for the action drawer.
    var actions: (@MainActor () -> [LauncherAction])?
    /// Runs when the launcher closes over the page, which may come back.
    var hidden: (@MainActor () -> Void)?
    /// Runs when the page is left.
    var closed: (@MainActor () -> Void)?
    var form: FormModel? { if case .form(let form) = content { return form }; return nil }
}

extension KeyCombination {
    static func command(_ key: Int, _ extra: Modifiers = []) -> KeyCombination { .init(key: key, modifiers: extra.union(.command)) }
    init(_ event: NSEvent) {
        var modifiers: Modifiers = []
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        self.init(key: Int(event.keyCode), modifiers: modifiers)
    }
}

/// Key codes used in this app, named once.
enum Key {
    static let a = 0, s = 1, d = 2, f = 3, c = 8, e = 14, r = 15, i = 34, p = 35, l = 37, q = 12, w = 13, j = 38, k = 40, n = 45, comma = 43
    static let returnKey = 36, tab = 48, space = 49, delete = 51, escape = 53, enter = 76, left = 123, right = 124, down = 125, up = 126, pageUp = 116, pageDown = 121
    static let digits = [18, 19, 20, 21, 23, 22, 26, 28, 25]
}

extension [LauncherItem] {
    /// Where every row is of the kind the heading names, repeating it on each row is noise.
    var withoutKind: [LauncherItem] { map { var item = $0; item.kind = ""; return item } }
}
