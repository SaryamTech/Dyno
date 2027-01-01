import AppKit
import DynoCore
import SwiftUI

private final class LauncherHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class LauncherPanel: CuedPanel {
    var handleKey: (NSEvent) -> Bool = { _ in false }
    var modifiersChanged: (NSEvent.ModifierFlags) -> Void = { _ in }
    var onScroll: (TimeInterval) -> Void = { _ in }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !isComposing, handleKey(event) { return }
        if event.type == .flagsChanged { modifiersChanged(event.modifierFlags) }
        if event.type == .scrollWheel { onScroll(event.timestamp) }
        super.sendEvent(event)
    }
    /// Keys with Command come here first. Without this the buttons of a page and Dyno’s menus would take them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, !isComposing, handleKey(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
    /// While an input method is composing, Return, arrows and Escape belong to it.
    private var isComposing: Bool { (firstResponder as? NSTextView)?.hasMarkedText() ?? false }
}

/// Owns the launcher window. It is built once and kept, so showing it only has to order it in.
@MainActor final class LauncherController: NSObject, NSWindowDelegate {
    static let size = CGSize(width: 760, height: 486)
    let model: LauncherModel
    private let store: DynoStore
    private let panel: LauncherPanel
    private let notice = NoticePanel()
    /// Set while a file dialog is open, so that losing the keyboard does not close the launcher.
    private var holdOpen = false
    private var fading: Task<Void, Never>?
    private var forgetting: Task<Void, Never>?
    private var keepsPages = false
    private var isHiding = false
    /// How long a page stays after another window took the keyboard.
    var patience = Duration.seconds(90)
    /// Runs before the launcher appears.
    var willShow: () -> Void = {}

    init(store: DynoStore, model: LauncherModel) {
        self.store = store
        self.model = model
        panel = LauncherPanel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .modalPanel
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.title = "Dyno Launcher"
        panel.delegate = self
        panel.handleKey = { [weak self] in self?.model.handle($0) ?? false }
        panel.modifiersChanged = { [weak self] in self?.model.modifiersChanged($0) }
        panel.onScroll = { [weak self] in self?.model.didScroll(at: $0) }
        model.announce = { [panel] text in
            guard NSWorkspace.shared.isVoiceOverEnabled else { return }
            NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        let view = LauncherHostingView(rootView: DynoThemedRoot(theme: store.theme) { LauncherView(model: model, clipsOuter: false) }.environmentObject(store))
        view.sizingOptions = []
        view.focusRingType = .none
        view.wantsLayer = true
        view.layer?.cornerRadius = 24
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        panel.contentView = view
        model.hide = { [weak self] in self?.hide(keepingPages: false) }
        model.putAside = { [weak self] in self?.hide() }
        model.notify = { [weak self] in self?.show(notice: $0) }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() { if panel.isVisible, panel.isKeyWindow { hide() } else { show() } }
    /// Opens with the page that was open a moment ago, or with the first page for something new.
    func show(_ tab: LauncherTab? = nil, fresh: Bool = false) {
        let wanted = store.state.preferences.appearance.nsAppearance
        if panel.appearance?.name != wanted?.name { panel.appearance = wanted }
        if !panel.isVisible {
            willShow()
            finishHiding()
            forgetting?.cancel()
            if fresh { model.startOver() }
            setMotion()
            model.willShow()
            place()
        }
        if let tab { model.open(tab) }
        panel.makeKeyAndOrderFront(nil)
    }
    func hide(keepingPages: Bool = true) {
        // Ordering out takes the keyboard away, which asks to hide once more.
        guard panel.isVisible, !isHiding else { return }
        isHiding = true
        defer { isHiding = false }
        keepsPages = keepingPages
        setMotion()
        // The keyboard goes back to the app in front at once. macOS fades what is left on the screen.
        panel.orderOut(nil)
        model.willHide()
        fading?.cancel()
        fading = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { self?.finishHiding(prewarm: true) }
        }
    }
    /// Clears up once nothing of it can be seen.
    private func finishHiding(prewarm: Bool = false) {
        guard let fading else { return }
        fading.cancel()
        self.fading = nil
        model.didHide(keepingPages: keepsPages)
        if prewarm, model.pages.isEmpty { model.prewarmHome() }
        guard !model.pages.isEmpty else { return }
        forgetting = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled { self?.model.startOver(); self?.model.prewarmHome() }
        }
    }
    private func setMotion() {
        let wanted: NSWindow.AnimationBehavior = store.state.preferences.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : .utilityWindow
        if panel.animationBehavior != wanted { panel.animationBehavior = wanted }
    }
    func windowDidResignKey(_ notification: Notification) {
        guard !holdOpen else { return }
        hide()
    }
    /// Keeps the launcher in place while a file dialog or system permission prompt has the keyboard.
    func whileHeldOpen<Result>(activate: Bool = true, _ work: () async -> Result) async -> Result {
        holdOpen = true
        panel.level = .floating
        if activate { NSApp.activate(ignoringOtherApps: true) }
        let result = await work()
        panel.level = .modalPanel
        if panel.isVisible { panel.makeKeyAndOrderFront(nil) }
        holdOpen = false
        return result
    }
    func show(notice text: String) { notice.show(text, store: store) }

    private func place() {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let height = min(Self.size.height, area.height - 24), width = min(Self.size.width, area.width - 24)
        let top = area.maxY - max(12, (area.height - height) * 0.32)
        let target = CGRect(x: (area.midX - width / 2).rounded(), y: (top - height).rounded(), width: width, height: height)
        if panel.frame != target {
            panel.setFrame(target, display: false)
            panel.invalidateShadow()
        }
    }
}

/// A one-line message on the screen for results that arrive after the launcher has closed.
@MainActor final class NoticePanel {
    private var panel: NSPanel?
    private var task: Task<Void, Never>?

    func show(_ text: String, store: DynoStore) {
        guard let screen = NSScreen.main else { return }
        let panel = self.panel ?? {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .statusBar
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            return panel
        }()
        self.panel = panel
        let view = NSHostingView(rootView: DynoThemedRoot(theme: store.theme) { NoticeView(text: text) }.environmentObject(store))
        view.wantsLayer = true
        view.layer?.cornerRadius = 20
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        let wanted = store.state.preferences.appearance.nsAppearance
        if panel.appearance?.name != wanted?.name { panel.appearance = wanted }
        panel.contentView = view
        let size = view.fittingSize
        panel.setFrame(CGRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.visibleFrame.minY + 72, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(min(6, 2 + Double(text.count) / 30)))
            if !Task.isCancelled { self?.panel?.orderOut(nil) }
        }
    }
}

private struct NoticeView: View {
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            DynoLogoView(animated: false).frame(width: 20, height: 20)
            Text(text).font(.system(size: 13, weight: .medium)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .frame(maxWidth: 460).fixedSize(horizontal: true, vertical: true)
        .background { DynoBackdrop(outline: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(DynoPalette.hairline))
    }
}
