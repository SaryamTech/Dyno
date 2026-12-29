import AppKit
import Carbon
import DynoCore

/// Gets text out of and into the app the user is working in.
@MainActor final class TextOutput {
    /// Clipboard history leaves these changes alone: they are Dyno's own, and temporary.
    private(set) var ownChange = 0
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    func copy(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    /// Puts text where the cursor is, and gives the clipboard back afterwards.
    func paste(_ text: String, cursorBack: Int = 0) async throws {
        guard Accessibility.isAllowed else {
            copy(text)
            Accessibility.request()
            throw DynoError("Copied. To paste directly, allow Dyno under Privacy & Security → Accessibility.")
        }
        let saved = snapshot()
        let board = NSPasteboard.general
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: Self.transient)
        board.writeObjects([item])
        ownChange = board.changeCount
        try await pasteClipboard()
        if cursorBack > 0, cursorBack < 2000 { for _ in 0..<cursorBack { press(kVK_LeftArrow) } }
        try await Task.sleep(for: .milliseconds(250))
        restore(saved, unlessChangedSince: ownChange)
    }
    /// Sends Command-V with whatever the clipboard holds.
    func pasteClipboard() async throws {
        try Accessibility.require(for: "paste into other apps")
        // The launcher has just closed; the other app needs a moment to have the keyboard again.
        try await Task.sleep(for: .milliseconds(80))
        press(kVK_ANSI_V, .maskCommand)
        try await Task.sleep(for: .milliseconds(60))
    }
    func deleteBackward(_ count: Int) { for _ in 0..<count { press(kVK_Delete) } }

    private func press(_ key: Int, _ flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    /// The selected text: asked for directly, or through Copy in apps that do not answer.
    func selectedText() async throws -> String {
        try Accessibility.require(for: "read the selected text")
        guard let app = NSWorkspace.shared.frontmostApplication else { return "" }
        let element = Accessibility.app(app.processIdentifier)
        if let focused = Accessibility.element(element, kAXFocusedUIElementAttribute) {
            let text = Accessibility.text(focused, kAXSelectedTextAttribute)
            if !text.isEmpty { return text }
        }
        let board = NSPasteboard.general
        let saved = snapshot(), before = board.changeCount
        try await Task.sleep(for: .milliseconds(80))
        press(kVK_ANSI_C, .maskCommand)
        for _ in 0..<12 where board.changeCount == before { try await Task.sleep(for: .milliseconds(30)) }
        guard board.changeCount != before else { return "" }
        ownChange = board.changeCount
        let text = board.string(forType: .string) ?? ""
        restore(saved, unlessChangedSince: ownChange)
        return text
    }

    private func snapshot() -> [NSPasteboardItem] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
    }
    private func restore(_ items: [NSPasteboardItem], unlessChangedSince count: Int) {
        let board = NSPasteboard.general
        guard board.changeCount == count else { return }
        board.clearContents()
        if !items.isEmpty { board.writeObjects(items) }
        ownChange = board.changeCount
    }
}

/// Fills in placeholders with the current clipboard, selection and the user's answers.
@MainActor struct PlaceholderFiller {
    let output: TextOutput
    func fill(_ source: String, arguments: [String: String], forLink: Bool = false) async throws -> (text: String, charactersAfterCursor: Int?) {
        let text = PlaceholderText(source)
        var context = PlaceholderText.Context()
        context.arguments = arguments
        context.clipboard = NSPasteboard.general.string(forType: .string) ?? ""
        if text.usesSelection {
            context.selection = try await output.selectedText()
            if context.selection.isEmpty { throw DynoError("Select some text first, then run this again.") }
        }
        return text.expanded(context, forLink: forLink)
    }
}

/// Replaces snippet keywords while the user types in other apps.
@MainActor final class SnippetExpander {
    private let output: TextOutput
    private let library: LibraryStore
    private var trigger = SnippetTrigger(keywords: [:])
    private var monitors: [Any] = []
    init(output: TextOutput, library: LibraryStore) { self.output = output; self.library = library }

    var isRunning: Bool { !monitors.isEmpty }
    func update(enabled: Bool) {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        trigger = SnippetTrigger(keywords: Dictionary(library.library.snippets.map { ($0.keyword, $0.id) }) { first, _ in first })
        guard enabled, Accessibility.isAllowed, library.library.snippets.contains(where: { !$0.keyword.isEmpty }) else { return }
        // macOS sends nothing here while a password field has the keyboard.
        if let keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in MainActor.assumeIsolated { self?.typed(event) } }) { monitors.append(keys) }
        if let mouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in MainActor.assumeIsolated { self?.trigger.reset() } }) { monitors.append(mouse) }
    }
    private func typed(_ event: NSEvent) {
        if !event.modifierFlags.isDisjoint(with: [.command, .control]) { trigger.reset(); return }
        if Int(event.keyCode) == Key.delete { trigger.backspace(); return }
        guard let text = event.characters, !text.isEmpty, !text.unicodeScalars.contains(where: { $0.value < 32 && $0.value != 13 || (0xF700...0xF8FF).contains($0.value) }) else { trigger.reset(); return }
        guard let match = trigger.type(text), let snippet = library.library.snippets.first(where: { $0.id == match.id }) else { return }
        Task {
            // Values that have to be asked for cannot be filled in while typing.
            guard PlaceholderText(snippet.text).arguments.isEmpty, !PlaceholderText(snippet.text).usesSelection else { return }
            guard let filled = try? await PlaceholderFiller(output: output).fill(snippet.text, arguments: [:]) else { return }
            output.deleteBackward(match.deleteCount)
            try? await output.paste(filled.text + match.delimiter, cursorBack: filled.charactersAfterCursor.map { $0 + match.delimiter.count } ?? 0)
        }
    }
}
