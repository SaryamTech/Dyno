import AppKit
import Carbon
import DynoCore
import SwiftUI

#if !DYNO_HOSTED
@main struct DynoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        // Dyno has no window of its own. Its settings are a page of the island, so Command-comma leads there.
        Settings { EmptyView() }.commands {
            CommandGroup(replacing: .appSettings) { Button("Settings…") { delegate.openSettings() }.keyboardShortcut(",") }
        }
    }
}
#endif

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: DynoStore!
    private var island: IslandController!
    private var launcher: LauncherServices!
    private var mcpServer: DynoMCPServer!
    private var welcome: WelcomeWindow!
    private var statusItem: NSStatusItem!
    private var observers: [NSObjectProtocol] = []
    private let breakScreen = BreakScreenController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store = DynoStore()
        launcher = LauncherServices(store: store, spotlight: SpotlightQuiet())
        mcpServer = DynoMCPServer(store: store, launcher: launcher)
        store.syncMCP = { [weak self] in self?.mcpServer?.sync() }
        island = IslandController(store: store, launcher: launcher)
        welcome = WelcomeWindow(store: store, launcher: launcher)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menuIcon = NSImage(size: NSSize(width: 20, height: 20), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(DinosaurMark.path(in: rect))
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath(using: .evenOdd)
            return true
        }
        menuIcon.isTemplate = true
        menuIcon.accessibilityDescription = "Dyno"
        statusItem.button?.image = menuIcon
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        observe(.dynoBreakStarted) { [weak self] in
            guard let self else { return }
            breakScreen.show(store: store, kind: .focus)
        }
        observe(.dynoEyeBreakStarted) { [weak self] in
            guard let self else { return }
            breakScreen.show(store: store, kind: .eyeBreak)
        }
        observe(.dynoSetupFinished) { [weak self] in
            self?.launcher.start()
            self?.mcpServer.sync()
        }
        observe(.dynoShowWelcome) { [weak self] in self?.island.collapse(); self?.welcome.show() }
        registerShortcuts()
        launcher.start()
        mcpServer.sync()
        island.start()
        if WelcomeView.Occasion.due(store.state.preferences, LegalDocuments.configuration) != nil { welcome.show() }
        if !store.needsOnboarding { Task { [store] in try? await Task.sleep(for: .seconds(1)); await store?.prepare() } }
    }

    private func observe(_ name: Notification.Name, action: @escaping @MainActor () -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(action) })
    }
    @objc private func statusClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp else { island.toggle(); return }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, key: String = "", tab: IslandTab? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.representedObject = tab?.rawValue
            menu.addItem(item)
        }
        if let version = store.availableUpdate { add("Get Dyno \(version)…", #selector(openUpdatePage)); menu.addItem(.separator()) }
        add("Open Launcher", #selector(openLauncher))
        menu.addItem(.separator())
        for tab in store.visibleTabs { add(tab.title, #selector(selectTab(_:)), tab: tab) }
        menu.addItem(.separator())
        add("Quit Dyno", #selector(quit), key: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }
    @objc private func selectTab(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String, let tab = IslandTab(rawValue: rawValue) else { return }
        island.show(tab)
    }
    @objc private func openLauncher() { if store.needsOnboarding { welcome.show() } else { launcher.controller.show() } }
    /// Opening Dyno again, from Applications for example, should show that it runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard store != nil else { return false }
        if store.needsOnboarding { welcome.show() } else { island.show(.overview) }
        return false
    }
    @objc private func openUpdatePage() { store.openUpdatePage() }
    @objc private func quit() { NSApp.terminate(nil) }
    func openSettings() { island?.show(.settings) }
    private func registerShortcuts() {
        let shortcuts = [
            ("island.toggle", "the island", KeyCombination(key: kVK_Space, modifiers: [.control, .option]), false),
            ("island.reveal", "showing the island", KeyCombination(key: kVK_ANSI_D, modifiers: [.control, .option]), true)
        ]
        for (name, owner, combination, forceShow) in shortcuts where !launcher.hotkeys.set(name, owner: owner, to: combination, action: { [weak self] in self?.island.shortcutPressed(forceShow: forceShow) }) {
            store.showToast("\(combination.text) could not be registered; use the menu-bar icon or the other shortcut.")
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        guard store != nil else { return }
        mcpServer?.stop()
        store.saveNow()
        store.media.disconnect()
        launcher.stop()
        island.close()
        breakScreen.dismiss()
    }
}
