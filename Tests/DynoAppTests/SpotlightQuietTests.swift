import AppKit
import DynoCore

/// The launcher's shortcut and Spotlight's, from the settings to quitting. The keys are ones nobody presses, because the test
/// really registers them; the window server and the helper are stand-ins.
@objcMembers final class SpotlightQuietTests: DynoTestCase {
    private final class Helper { var running = 0, starts = 0; var fails = false; var ended: (@MainActor () -> Void)? }
    private let shared = KeyCombination(key: 80, modifiers: [.control, .option, .shift, .command]), other = KeyCombination(key: 79, modifiers: [.control, .option, .shift, .command])
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("spotlight-\(UUID().uuidString)/record.json")

    @MainActor private func start(_ system: StandInHotkeys, _ helper: Helper, process: Int32 = 1) -> LauncherServices {
        system.keys[.search] = shared
        let claims = SpotlightClaims(system: system, file: file) { _ in true }
        let quiet = SpotlightQuiet(claims: claims, copy: RunningCopy(process: process, started: 1)) { _, ended in
            if helper.fails { throw CocoaError(.fileNoSuchFile) }
            helper.running += 1; helper.starts += 1; helper.ended = ended
            return { helper.running -= 1 }
        }
        _ = LauncherFixture.services()
        let store = DynoStore(preview: true)
        store.state.preferences.onboardingComplete = true
        store.state.preferences.acceptedLegalVersion = LegalDocuments.configuration.version
        store.state.preferences.launcher.shortcut = shared
        let services = LauncherServices(store: store, spotlight: quiet)
        services.apply()
        return services
    }
    /// macOS registers the same keys only once for one process.
    @MainActor private func finish(_ services: LauncherServices) { services.stop(); services.preferences.shortcutEnabled = false }
    private func remove() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    @MainActor func testEveryWayToNoLongerNeedIt() {
        defer { remove() }
        let system = StandInHotkeys(), helper = Helper(), services = start(system, helper)
        defer { finish(services) }
        func expectOff(_ off: Bool, _ when: String) {
            XCTAssertEqual(system.isOn(.search), !off, when)
            XCTAssertEqual(helper.running, off ? 1 : 0, "The helper: \(when)")
            XCTAssertTrue(system.isOn(.finderWindow), when)
        }
        expectOff(true, "After the start")
        services.preferences.shortcut = other
        expectOff(false, "Another shortcut")
        services.preferences.shortcut = shared
        expectOff(true, "The same one again")
        services.preferences.shortcutEnabled = false
        expectOff(false, "The launcher's shortcut switched off")
        services.preferences.shortcutEnabled = true
        services.preferences.quietSpotlight = false
        expectOff(false, "Not wanted in the settings")
        services.preferences.quietSpotlight = true
        expectOff(true, "Wanted again")
        system.keys[.search] = other
        services.spotlight?.check()
        expectOff(false, "Spotlight got other keys")
        system.keys[.search] = shared
        services.spotlight?.check()
        expectOff(true, "and its old ones")
        services.stop()
        expectOff(false, "Dyno has quit")
        XCTAssertEqual(system.changes.count, 10, "Each time once off and once on")
    }
    @MainActor func testItGoesOffAgainAfterWakeAndAppChanges() {
        defer { remove() }
        let system = StandInHotkeys(), helper = Helper(), services = start(system, helper)
        defer { finish(services) }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didActivateApplicationNotification] {
            system.on.insert(.search)
            NSWorkspace.shared.notificationCenter.post(name: name, object: NSWorkspace.shared)
            XCTAssertFalse(system.isOn(.search), name.rawValue)
        }
        XCTAssertEqual(helper.starts, 1)
    }
    /// Without the calls that quiet Spotlight, Command-Space would open both.
    @MainActor func testWithoutAWayToQuietSpotlightItKeepsItsKeys() {
        let services = LauncherFixture.services()
        defer { services.preferences.shortcutEnabled = false; XCTAssertNil(services.activeShortcut) }
        guard services.launcherConflict(LauncherPreferences.defaultShortcut) != nil else { return } // Off or moved on this Mac: the keys are free.
        services.preferences.replacesSpotlight = true
        XCTAssertEqual(services.activeShortcut, LauncherPreferences.otherShortcut)
        XCTAssertNotNil(services.store.toast)
    }
    @MainActor func testNothingIsSwitchedOffWithoutTheHelper() {
        defer { remove() }
        let system = StandInHotkeys(), helper = Helper()
        helper.fails = true
        let services = start(system, helper)
        defer { finish(services) }
        XCTAssertTrue(system.isOn(.search))
        XCTAssertEqual(services.spotlight?.failed, true)
        helper.fails = false
        services.spotlight?.check()
        XCTAssertFalse(system.isOn(.search))
        XCTAssertEqual(services.spotlight?.failed, false)
        // The helper ends and cannot be started again.
        helper.running = 0; helper.fails = true
        helper.ended?()
        services.spotlight?.check()
        XCTAssertTrue(system.isOn(.search))
    }
    @MainActor func testTheSettingShowsOnlyWhereItApplies() {
        defer { remove() }
        let system = StandInHotkeys(), services = start(system, Helper())
        defer { finish(services) }
        XCTAssertEqual(services.spotlight?.clashes(with: shared), true)
        XCTAssertEqual(services.spotlight?.clashes(with: other), false)
        services.preferences.quietSpotlight = false
        XCTAssertEqual(services.spotlight?.clashes(with: shared), true, "To switch it on again")
        system.on.remove(.search); system.savedAsOff = [.search]
        XCTAssertEqual(services.spotlight?.clashes(with: shared), false, "Already off in System Settings")
    }
    @MainActor func testSpotlightsKeysCanBeChosenForTheLauncher() {
        defer { remove() }
        let system = StandInHotkeys(), services = start(system, Helper())
        defer { finish(services) }
        system.keys[.search] = KeyCombination(key: 49, modifiers: [.command])
        XCTAssertNil(services.launcherConflict(KeyCombination(key: 49, modifiers: [.command])))
        XCTAssertEqual(services.launcherConflict(KeyCombination(key: 49, modifiers: [])), .needsModifier)
        services.hotkeys.set("command:test", owner: "Test", to: other) {}
        system.keys[.search] = other
        XCTAssertEqual(services.launcherConflict(other), .dyno("Test"))
    }
    @MainActor func testOldSettingsKeepTheirShortcutAndGetTheNewDefault() throws {
        let old = try JSONDecoder().decode(LauncherPreferences.self, from: Data(#"{"shortcut":{"key":49,"modifiers":8}}"#.utf8))
        XCTAssertEqual(old.shortcut.text, "⌘Space")
        XCTAssertTrue(old.quietSpotlight)
    }
}
