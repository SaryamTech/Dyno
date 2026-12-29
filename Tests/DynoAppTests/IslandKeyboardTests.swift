import AppKit
import DynoCore

/// Who gets the keyboard, and where the Tab key goes.
///
/// When an app has started, when one of its windows closes and after a change of space, display or app in front, AppKit gives the
/// keyboard to any window that is visible and says it can have it. It takes the keyboard from another app for that. Whether this
/// really happens depends on the screen being unlocked, so these tests look at what AppKit asks.
@objcMembers final class IslandKeyboardTests: DynoTestCase {
    @MainActor private func island(settled: Bool = true) -> (IslandController, LauncherServices) {
        let services = LauncherFixture.services()
        if settled { services.store.state.preferences.acceptedLegalVersion = LegalDocuments.configuration.version }
        services.store.state.preferences.reduceMotion = true
        services.store.state.preferences.hideInFullscreen = false
        return (IslandController(store: services.store, launcher: services), services)
    }
    @MainActor private func mayGetTheKeyboard(_ island: IslandController) -> Bool { island.panel.isVisible && island.panel.canBecomeKey }

    @MainActor func testTheClosedIslandNeverGetsTheKeyboard() async throws {
        let (island, services) = island(), store = services.store
        defer { island.close(); services.controller.hide() }
        XCTAssertFalse(island.panel.canBecomeKey, "Before it is on the screen")
        island.start()
        XCTAssertTrue(island.panel.isVisible)
        XCTAssertFalse(mayGetTheKeyboard(island), "At the start")
        island.panel.makeKey()
        XCTAssertFalse(island.panel.isKeyWindow)
        store.hovering = true
        XCTAssertFalse(mayGetTheKeyboard(island), "Under the pointer")
        store.hovering = false

        let ways: [(String, () -> Void, () -> Void)] = [
            ("the shortcut or the menu bar", { island.toggle() }, { island.toggle() }),
            ("a page from the menu", { island.show(.notes) }, { island.collapse() }),
            ("its header", { store.expanded = true }, { store.expanded = false }),
            ("the launcher", { island.toggle() }, { services.controller.show() })
        ]
        for (name, open, close) in ways {
            open()
            XCTAssertTrue(mayGetTheKeyboard(island), "Opened with \(name)")
            close()
            XCTAssertFalse(mayGetTheKeyboard(island), "Closed with \(name)")
        }
        XCTAssertTrue(services.controller.isVisible)
        services.controller.hide()
        XCTAssertFalse(mayGetTheKeyboard(island), "After the launcher has closed")
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: NSWorkspace.shared)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(mayGetTheKeyboard(island), "After waking, another space and another display")
    }
    @MainActor func testTheIslandStaysClosedUntilTheWelcomeIsDone() {
        let (island, services) = island(settled: false), store = services.store
        defer { island.close() }
        store.state.preferences.onboardingComplete = false
        var taken = 0
        island.takeKeyboard = { taken += 1 }
        island.start()
        XCTAssertFalse(store.expanded)
        XCTAssertFalse(mayGetTheKeyboard(island), "The welcome has a window of its own")
        XCTAssertEqual(taken, 0)
        island.shortcutPressed(forceShow: true)
        XCTAssertTrue(mayGetTheKeyboard(island), "Opened on purpose, it leads back to the welcome")
        XCTAssertEqual(store.islandLayout, .onboarding)
        store.expanded = false
        XCTAssertFalse(mayGetTheKeyboard(island))
    }

    // MARK: Tab

    @MainActor func testAfterAClickOnATabTheKeyboardGoesToTheHeaderAndThenThePage() async throws {
        let (island, _) = island()
        defer { island.close() }
        UserDefaults.standard.setVolatileDomain(["AppleKeyboardUIMode": 2], forName: UserDefaults.argumentDomain)
        island.start()
        // On a control that goes away with its page, on the last tab, and nowhere.
        for (steps, backwards) in [(3, false), (1, true), (0, false)] {
            island.show(.timers)
            island.panel.makeFirstResponder(nil)
            try await settle()
            for _ in 0..<steps { try await tab(island, backwards: backwards) }
            XCTAssertEqual(island.panel.firstResponder === island.panel, steps == 0)
            try await choose(.notes, island)
            XCTAssertTrue(island.panel.firstResponder === island.panel, "A click leaves nothing outlined, \(steps) steps")
        }
        try await tab(island)
        let header = island.panel.firstResponder as? NSView
        XCTAssertTrue(header.map { $0.convert($0.bounds, to: nil).maxY > island.panel.frame.height - 5 } ?? false, "The header comes first")
        try await tab(island)
        XCTAssertTrue(island.panel.firstResponder is NSTextView, "Then the first control of the page, the note")
    }
    @MainActor func testTabReachesEverySwitchForTheTabs() async throws {
        let (island, _) = island()
        defer { island.close() }
        UserDefaults.standard.setVolatileDomain(["AppleKeyboardUIMode": 2], forName: UserDefaults.argumentDomain)
        island.start()
        island.show(.settings)
        try await settle()
        // The outline of the focused control tells where the focus is. The page ends after 46 stops, the bar has nine more.
        var rows: [CGFloat: Set<CGFloat>] = [:]
        for _ in 0..<60 {
            try await tab(island)
            if let place = focusCue(in: island.panel.contentView), place.size == DynoSwitchStyle.size { rows[place.minY, default: []].insert(place.minX) }
        }
        XCTAssertTrue(rows.count > 10, "The walk went through the page")
        XCTAssertEqual(rows.values.filter { $0.count == 2 }.count, 4, "Only the eight switches for the tabs stand in two columns")
    }

    // MARK: Events

    @MainActor private func settle() async throws { try await Task.sleep(for: .milliseconds(500)) }
    /// Through the queue of the app, so that it is the current event while it is handled.
    @MainActor private func handle(_ events: [NSEvent?]) {
        for case let event? in events {
            NSApp.postEvent(event, atStart: false)
            while let next = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(next) }
        }
    }
    @MainActor private func click(_ island: IslandController, x: CGFloat, fromTop y: CGFloat) {
        let place = NSPoint(x: x, y: island.panel.frame.height - y)
        handle([NSEvent.EventType.leftMouseDown, .leftMouseUp].map {
            NSEvent.mouseEvent(with: $0, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: island.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        })
    }
    @MainActor private func choose(_ tab: IslandTab, _ island: IslandController) async throws {
        // The bar: 20 points of clear window, the shoulder and the margin on each side.
        let tabs = IslandTab.allCases, inset: CGFloat = 54, width = (island.panel.frame.width - 2 * inset) / CGFloat(tabs.count)
        guard let index = tabs.firstIndex(of: tab) else { return }
        click(island, x: inset + width * (CGFloat(index) + 0.5), fromTop: island.panel.frame.height - 37)
        try await settle()
    }
    @MainActor private func tab(_ island: IslandController, backwards: Bool = false) async throws {
        handle([NSEvent.EventType.keyDown, .keyUp].map {
            NSEvent.keyEvent(with: $0, location: .zero, modifierFlags: backwards ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: island.panel.windowNumber, context: nil, characters: backwards ? "\u{19}" : "\t", charactersIgnoringModifiers: backwards ? "\u{19}" : "\t", isARepeat: false, keyCode: 48)
        })
        try await Task.sleep(for: .milliseconds(30))
    }
    /// Where the outline of the focused control is on the scrolling page.
    @MainActor private func focusCue(in view: NSView?) -> CGRect? {
        guard let view else { return nil }
        if view is FocusAnchor { return view.convert(view.bounds, to: view.enclosingScrollView?.documentView) }
        for part in view.subviews { if let place = focusCue(in: part) { return place } }
        return nil
    }
}
