import AppKit
import DynoCore

/// Launcher services for tests: a preview store, no shortcuts registered and no window on the screen.
@MainActor enum LauncherFixture {
    static func services() -> LauncherServices {
        _ = NSApplication.shared
        let store = DynoStore(preview: true)
        store.state.preferences.onboardingComplete = true
        store.state.preferences.launcher.shortcutEnabled = false
        try? FileManager.default.removeItem(at: DynoFolders.support.appendingPathComponent("Launcher"))
        try? FileManager.default.removeItem(at: DynoFolders.support.appendingPathComponent("Clipboard"))
        return LauncherServices(store: store)
    }
}
