import AppKit
import SwiftUI

/// The window of the first start and of every update. It comes back until the terms are accepted.
@MainActor final class WelcomeWindow {
    final class Window: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
        /// Every control draws Dyno's own focus cue.
        override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
            (responder as? NSView)?.focusRingType = .none
            return super.makeFirstResponder(responder)
        }
        override func cancelOperation(_ sender: Any?) { close() }
        override func performClose(_ sender: Any?) { close() }
    }
    private let store: DynoStore
    private let launcher: LauncherServices
    private var window: NSWindow?
    private var closing: NSObjectProtocol?
    var isVisible: Bool { window != nil }

    init(store: DynoStore, launcher: LauncherServices) { self.store = store; self.launcher = launcher }

    func show() {
        if window == nil { open() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close() }

    private func open() {
        let window = Window(contentRect: CGRect(origin: .zero, size: WelcomeScene.size), styleMask: [.borderless, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.moveToActiveSpace]
        window.title = "Welcome to Dyno"
        window.appearance = NSAppearance(named: .darkAqua)
        let metadata = LegalDocuments.configuration, occasion = WelcomeView.Occasion.due(store.state.preferences, metadata) ?? .again
        // Once is enough for an update. A copy in the installer does not count; Dyno does not live there.
        if occasion == .updated, !WelcomeView.runningFromDiskImage { store.state.preferences.lastRelease = metadata.release; store.changed() }
        let view = WelcomeView(launcher: launcher, occasion: occasion) { [weak self] in self?.close() }
        let hosting = NSHostingView(rootView: view.environmentObject(store))
        hosting.focusRingType = .none
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = 26
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true
        window.contentView = hosting
        window.center()
        window.invalidateShadow()
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            // The picture moves only while there is a window.
            MainActor.assumeIsolated { self?.closed() }
        }
        self.window = window
    }
    private func closed() {
        if let closing { NotificationCenter.default.removeObserver(closing) }
        closing = nil
        window = nil
    }
}
