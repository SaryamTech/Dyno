import AppKit
import DynoCore

/// The island's own window, driven the way the app does it.
@objcMembers final class IslandControllerTests: DynoTestCase {
    @MainActor private func island() -> (IslandController, LauncherServices) {
        let services = LauncherFixture.services()
        services.store.state.preferences.acceptedLegalVersion = LegalDocuments.configuration.version
        services.store.state.preferences.reduceMotion = true
        services.store.state.preferences.hideInFullscreen = false
        let island = IslandController(store: services.store, launcher: services)
        island.start()
        return (island, services)
    }
    @MainActor func testOnlyOpeningTakesTheKeyboard() {
        let (island, services) = island(), store = services.store
        defer { island.close() }
        var taken = 0
        island.takeKeyboard = { taken += 1 }
        store.changed()
        store.hovering = true
        store.hovering = false
        XCTAssertEqual(taken, 0)
        island.toggle()
        XCTAssertTrue(store.expanded)
        XCTAssertEqual(taken, 1)
        store.tab = .notes
        store.changed()
        store.addTask("Tea")
        XCTAssertEqual(taken, 1, "A change on the open island must not take the keyboard from another window")
        island.show(.focus)
        XCTAssertEqual(taken, 2, "Asked for again, for example from the menu bar")
        island.toggle()
        XCTAssertEqual(taken, 2)
    }
    @MainActor func testTheLauncherClosesTheIsland() {
        let (island, services) = island(), store = services.store
        defer { island.close(); services.controller.hide() }
        island.toggle()
        var taken = 0
        island.takeKeyboard = { taken += 1 }
        services.controller.show()
        XCTAssertFalse(store.expanded)
        store.changed()
        XCTAssertEqual(taken, 0)
        XCTAssertTrue(services.controller.isVisible)
    }
    @MainActor func testEveryChangeMovesTheWindowOnce() async throws {
        let (island, services) = island(), store = services.store
        defer { island.close() }
        final class Moves: @unchecked Sendable { var count = 0 }
        let moves = Moves()
        let watching = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: island.panel, queue: nil) { _ in moves.count += 1 }
        defer { NotificationCenter.default.removeObserver(watching) }
        // All pages have the same size, so only opening and closing move the window.
        let changes: [(Int, () -> Void)] = [(1, { store.expanded = true }), (0, { store.tab = .notes }), (0, { store.tab = .overview }), (0, { store.showingControls = true }), (1, { store.expanded = false })]
        for (expected, change) in changes {
            moves.count = 0
            change()
            store.changed()
            try await Task.sleep(for: .milliseconds(20))
            XCTAssertEqual(moves.count, expected)
            XCTAssertEqual(island.panel.frame.size, store.metrics.frame.size)
        }
    }
    @MainActor func testTheDashboardSamplesOnlyWhileItIsOpen() {
        let (island, services) = island(), store = services.store
        defer { island.close() }
        XCTAssertFalse(store.monitor.isRunning)
        store.expanded = true
        XCTAssertTrue(store.monitor.isRunning)
        store.expanded = false
        XCTAssertFalse(store.monitor.isRunning, "Stops when closing starts, not when the page has faded")
        store.expanded = true
        XCTAssertTrue(store.monitor.isRunning, "Opened again before the page was gone")
        store.showingControls = true
        XCTAssertFalse(store.monitor.isRunning)
        store.tab = .overview
        XCTAssertTrue(store.monitor.isRunning)
        store.expanded = false
    }
    @MainActor func testOpeningAndClosingIslandLeavesNoFocusOutline() {
        let (island, services) = island(), store = services.store
        defer { island.close() }
        UserDefaults.standard.setVolatileDomain(["AppleKeyboardUIMode": 2], forName: UserDefaults.argumentDomain)
        island.show(.settings)
        XCTAssertTrue(store.expanded)
        XCTAssertTrue(island.panel.firstResponder === island.panel, "Opening does not auto-focus the header")
        island.collapse()
        XCTAssertFalse(store.expanded)
        XCTAssertTrue(island.panel.firstResponder === island.panel, "Collapsing leaves nothing focused")
    }
    @MainActor func testSystemRefreshAsyncDoesNotBlockMainThread() async throws {
        let service = SystemService()
        let start = CFAbsoluteTimeGetCurrent()
        var completed = false
        service.refreshAsync(includeBluetooth: false) { completed = true }
        let mainThreadMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        XCTAssertTrue(mainThreadMs < 15, "refreshAsync must return immediately without blocking main thread (\(mainThreadMs) ms)")
        for _ in 0..<200 where !completed { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(completed)
    }
    @MainActor func testGlobalClickInsideIslandNeverCollapses() {
        let (island, services) = island(), store = services.store
        defer { island.close() }
        island.show(.settings)
        XCTAssertTrue(store.expanded)
        let frame = store.metrics.frame
        // Center, bottom nav bar margin, and near left/right edges inside the island never dismiss it.
        XCTAssertFalse(island.shouldCollapseOnGlobalClick(at: CGPoint(x: frame.midX, y: frame.midY)))
        XCTAssertFalse(island.shouldCollapseOnGlobalClick(at: CGPoint(x: frame.midX, y: frame.minY + 4)))
        XCTAssertFalse(island.shouldCollapseOnGlobalClick(at: CGPoint(x: frame.minX + 6, y: frame.minY + 20)))
        // Only clicks genuinely outside the island on the screen collapse it.
        XCTAssertTrue(island.shouldCollapseOnGlobalClick(at: CGPoint(x: frame.midX, y: frame.minY - 20)))
        XCTAssertTrue(island.shouldCollapseOnGlobalClick(at: CGPoint(x: frame.minX - 20, y: frame.midY)))
        island.collapse()
    }
    @MainActor func testCommandNumberSwitchesIslandTabsBidirectionally() {
        let (island, services) = island(), store = services.store
        defer { island.close() }
        func send(_ key: Int, _ flags: NSEvent.ModifierFlags) -> Bool {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: island.panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(key)) else { return false }
            return island.panel.performKeyEquivalent(with: event)
        }
        island.show(.overview)
        store.showingControls = true
        XCTAssertTrue(send(Key.digits[1], .command))
        XCTAssertEqual(store.tab, .focus)
        XCTAssertTrue(send(Key.digits[2], .option))
        XCTAssertEqual(store.focusSubtab, .timers)
        XCTAssertTrue(send(Key.digits[3], .command))
        XCTAssertEqual(store.tab, .notes)
        XCTAssertTrue(send(Key.digits[4], .command))
        XCTAssertEqual(store.tab, .settings)
        XCTAssertTrue(send(Key.digits[0], .command))
        XCTAssertEqual(store.tab, .overview)
        XCTAssertFalse(store.showingControls, "Command+1 returns straight to Home dashboard")
        island.collapse()
    }
}
