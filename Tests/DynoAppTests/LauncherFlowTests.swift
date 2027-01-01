import AppKit
import DynoCore
import SwiftUI

/// The launcher used through its keyboard handling, without a window.
@objcMembers final class LauncherFlowTests: DynoTestCase {
    @MainActor private func press(_ model: LauncherModel, _ key: Int, _ flags: NSEvent.ModifierFlags = [], _ text: String = "") -> Bool {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(key)) else { return false }
        return model.handle(event)
    }

    @MainActor func testSearchDrawerConfirmationAndEscape() throws {
        let services = LauncherFixture.services(), model = services.model
        var hidden = 0
        model.hide = { hidden += 1 }
        model.willShow()
        XCTAssertTrue(model.sections.contains { $0.title == "Commands" }, "The first page offers something")
        model.query = "empty trash"
        XCTAssertEqual(model.selectedItem?.id, "system:trash.empty")
        XCTAssertTrue(press(model, Key.returnKey))
        XCTAssertEqual(model.confirming?.confirmation?.button, "Empty Trash", "Destructive commands ask first")
        XCTAssertTrue(press(model, Key.returnKey))
        XCTAssertNotNil(model.confirming) // A second Return does not carry it out.
        XCTAssertTrue(press(model, Key.escape))
        XCTAssertNil(model.confirming)
        XCTAssertEqual(hidden, 0)
        XCTAssertTrue(press(model, Key.k, .command))
        XCTAssertNotNil(model.drawer)
        for letter in ["a", "l", "i", "a", "s"] { _ = press(model, 0, [], letter) }
        XCTAssertEqual(model.drawer?.visible.map(\.title), ["Set alias and shortcut…"])
        _ = press(model, Key.escape)
        XCTAssertNil(model.drawer)
        XCTAssertFalse(press(model, Key.a, [], "a"), "Ordinary typing goes to the text field")
        _ = press(model, Key.escape)
        XCTAssertEqual(model.query, "")
        _ = press(model, Key.escape)
        XCTAssertEqual(hidden, 1)
        model.didHide()
    }
    @MainActor func testVoiceOverHearsWhatTheArrowKeysAndMessagesDo() {
        let services = LauncherFixture.services(), model = services.model
        var heard: [String] = []
        model.announce = { heard.append($0) }
        model.willShow()
        model.query = "lock screen"
        XCTAssertEqual(heard, [], "Typing is read by the text field")
        let rows = model.sections.flatMap(\.items)
        _ = press(model, Key.down)
        XCTAssertEqual(heard.last, [rows[1].title, rows[1].kind, "2 of \(rows.count)"].filter { !$0.isEmpty }.joined(separator: ", "))
        _ = press(model, Key.up)
        XCTAssertEqual(heard.last, "Lock the screen, System, 1 of \(rows.count)")
        model.report("Copied.")
        XCTAssertEqual(heard.last, "Copied.")
        _ = press(model, Key.k, .command)
        let actions = model.drawer?.visible ?? []
        XCTAssertEqual(heard.last, "Actions, \(actions[0].title), 1 of \(actions.count)")
        _ = press(model, Key.down)
        XCTAssertEqual(heard.last, "\(actions[1].title), 2 of \(actions.count)")
        _ = press(model, Key.escape)
        model.perform(LauncherAction("Delete", "trash", confirmation: .init(title: "Delete it?", detail: "It is gone then.", button: "Delete")) {})
        XCTAssertEqual(heard.last, "Delete it? It is gone then. Command-Return confirms, Escape cancels.")
        model.didHide()
    }
    @MainActor func testOnlyCommandReturnConfirms() async throws {
        let services = LauncherFixture.services(), model = services.model
        model.willShow()
        var done = 0, refused = 0
        var action = LauncherAction("Delete", "trash", confirmation: .init(title: "Delete?", detail: "", button: "Delete"), after: .stay) { done += 1 }
        action.cancelled = { refused += 1 }
        model.perform(action)
        for key in [Key.returnKey, Key.enter, Key.returnKey] { XCTAssertTrue(press(model, key)) }
        XCTAssertNotNil(model.confirming)
        XCTAssertTrue(press(model, Key.returnKey, .command))
        XCTAssertNil(model.confirming)
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(done, 1)
        model.perform(action)
        _ = press(model, Key.escape)
        XCTAssertEqual(refused, 1)
        model.didHide()
    }
    @MainActor func testAClosedLauncherKeepsItsPagesForAWhile() async throws {
        let services = LauncherFixture.services(), controller = services.controller!, model = services.model
        controller.patience = .milliseconds(500)
        controller.show()
        model.query = "timer"
        var closed = 0, hidden = 0
        model.push("Page", closed: { closed += 1 }, hidden: { hidden += 1 }, view: EmptyPage())
        controller.hide()
        XCTAssertFalse(controller.isVisible)
        XCTAssertFalse(model.isVisible)
        XCTAssertEqual(hidden, 1, "A page can stop what must not go on unseen, such as the microphone")
        try await Task.sleep(for: .milliseconds(400))
        controller.show()
        XCTAssertEqual(model.pages.map(\.title), ["Page"], "Looking at another window does not lose the place")
        XCTAssertEqual(closed, 0)
        controller.hide()
        try await Task.sleep(for: .milliseconds(1000))
        XCTAssertEqual(closed, 1, "After a while the launcher starts again on the first page")
        XCTAssertTrue(model.pages.isEmpty && model.query.isEmpty)
        XCTAssertEqual(model.tab, .all)
        controller.show()
        model.open(.clipboard)
        controller.hide()
        controller.show()
        XCTAssertEqual(model.tab, .all, "Without a page there is no place to keep")
        controller.hide()
    }
    @MainActor func testAFinishedActionLeavesItsPage() async throws {
        let services = LauncherFixture.services(), controller = services.controller!, model = services.model
        controller.show()
        model.push("Page", view: EmptyPage())
        model.perform(LauncherAction("Paste", "doc") {})
        XCTAssertFalse(controller.isVisible)
        controller.show()
        XCTAssertTrue(model.pages.isEmpty)
        controller.hide()
    }
    @MainActor func testAnEditedFormIsKeptUntilItIsSavedOrDiscarded() async throws {
        let services = LauncherFixture.services(), controller = services.controller!, model = services.model
        controller.patience = .milliseconds(50)
        controller.show()
        services.edit(Snippet?.none)
        guard let form = model.pages.last?.form else { XCTAssertNotNil(model.pages.last?.form); return }
        form.change("text", to: "Half a sent")
        controller.hide()
        try await Task.sleep(for: .milliseconds(500))
        controller.show()
        XCTAssertEqual(model.pages.last?.form?.values["text"], "Half a sent")
        // Escape, the back button, a tab and a command with its own shortcut all ask first.
        let ways: [() -> Void] = [{ _ = self.press(model, Key.escape) }, { model.back() }, { model.open(.emoji) }]
        for leave in ways {
            leave()
            XCTAssertEqual(model.confirming?.confirmation?.button, "Discard")
            XCTAssertEqual(model.pages.count, 1)
            _ = press(model, Key.escape)
            XCTAssertNil(model.confirming)
            XCTAssertEqual(model.pages.last?.form?.values["text"], "Half a sent")
        }
        controller.hide()
        services.openSettings()
        XCTAssertEqual(model.pages.map(\.title), ["New snippet", "Launcher settings"], "Settings open on top of the form")
        _ = press(model, Key.escape)
        XCTAssertEqual(model.pages.count, 1)
        form.change("text", to: "")
        XCTAssertFalse(form.isEdited, "Back to where it started")
        form.change("name", to: "Greeting")
        form.change("text", to: "Hello")
        form.send()
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertTrue(services.library.library.snippets.contains { $0.name == "Greeting" })
        services.edit(Snippet?.none)
        model.pages.last?.form?.change("name", to: "Other")
        _ = press(model, Key.escape)
        _ = press(model, Key.returnKey, .command)
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(model.pages.isEmpty, "Discarded")
        services.edit(Snippet?.none)
        _ = press(model, Key.escape)
        XCTAssertTrue(model.pages.isEmpty, "An untouched form closes at once")
        controller.hide()
    }
    @MainActor func testSettingsAndQuitKeysStayInTheLauncher() {
        let services = LauncherFixture.services(), controller = services.controller!, model = services.model
        controller.show()
        XCTAssertTrue(press(model, Key.comma, .command))
        XCTAssertEqual(model.pages.last?.title, "Launcher settings")
        XCTAssertTrue(press(model, Key.comma, .command))
        XCTAssertEqual(model.pages.count, 1)
        XCTAssertTrue(press(model, Key.q, .command), "Closes the launcher instead of quitting Dyno")
        XCTAssertFalse(controller.isVisible)
        controller.show()
        model.confirm(LauncherAction("Delete", "trash", confirmation: .init(title: "Delete?", detail: "", button: "Delete")) {})
        XCTAssertTrue(press(model, Key.q, .command) && press(model, Key.comma, .command), "A question has to be answered first")
        XCTAssertNotNil(model.confirming)
        _ = press(model, Key.escape)
        controller.hide()
    }
    /// macOS offers Command keys to the menus before the window, so the panel has to take them earlier.
    @MainActor func testThePanelSeesCommandKeysBeforeTheMenus() {
        let panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        var seen: [UInt16] = []
        panel.handleKey = { seen.append($0.keyCode); return $0.keyCode == UInt16(Key.q) }
        for (key, handled) in [(Key.q, true), (Key.c, false)] {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(key)) else { continue }
            XCTAssertEqual(panel.performKeyEquivalent(with: event), handled)
        }
        XCTAssertEqual(seen, [UInt16(Key.q), UInt16(Key.c)])
    }
    @MainActor func testCommandsThatEndTheSessionWarn() {
        let services = LauncherFixture.services()
        for id in ["logout", "restart", "shutdown", "quitall", "trash.empty"] {
            XCTAssertEqual(services.entry("system:\(id)")?.item.actions().first?.confirmation?.destructive, true, id)
        }
    }
    /// Rows that slide under a resting pointer must not take the selection from the keyboard.
    @MainActor func testOnlyAMovingPointerSelects() {
        let services = LauncherFixture.services(), model = services.model
        model.willShow(pointer: CGPoint(x: 10, y: 10))
        let rows = model.sections.flatMap(\.items).map(\.id)
        model.pointer(over: rows[2], at: CGPoint(x: 10, y: 10))
        XCTAssertEqual(model.selection, rows[0], "The window opened under the pointer")
        model.pointer(over: rows[2], at: CGPoint(x: 11, y: 10))
        XCTAssertEqual(model.selection, rows[2])
        _ = press(model, Key.down)
        model.pointer(over: rows[1], at: CGPoint(x: 11, y: 10))
        XCTAssertEqual(model.selection, rows[3], "The list scrolled, the pointer did not move")
        model.didHide()
        model.willShow(pointer: CGPoint(x: 10, y: 10))
        model.pointer(over: rows[2], at: CGPoint(x: 11, y: 10))
        XCTAssertEqual(model.selection, rows[2], "The first movement after opening counts")
        model.didHide()
    }
    @MainActor func testTheDetailIsMadeOncePerSelection() {
        final class Source: LauncherSource {
            var changed: (() -> Void)?, made: [String] = []
            var prompt: String { "" }
            var showsDetail: Bool { true }
            func sections(for query: String) -> [LauncherSection] {
                [LauncherSection(title: "", items: ["a", "b"].map { id in LauncherItem(id: id, icon: .symbol("doc"), title: id, detail: { self.made.append(id); return LauncherDetail(content: .text(id)) }) { [] } })]
            }
            func empty(for query: String) -> LauncherEmpty { LauncherEmpty(symbol: "", title: "", detail: "") }
        }
        let services = LauncherFixture.services(), model = services.model, source = Source()
        model.willShow()
        model.push("Test", source)
        XCTAssertEqual(source.made, ["a"])
        _ = model.detail; _ = model.detail
        model.toggleDrawer()
        model.drawer = nil
        XCTAssertEqual(source.made, ["a"])
        _ = press(model, Key.down)
        XCTAssertEqual(source.made, ["a", "b"])
        model.didHide()
    }
    /// SwiftUI builds a section or a row of tiles again when its identity changes.
    @MainActor func testSectionsKeepTheirIdentityWhileTyping() {
        let services = LauncherFixture.services(), model = services.model
        model.willShow()
        model.query = "ca"
        let first = model.sections.first { $0.title == "Results" }
        model.query = "loc"
        let second = model.sections.first { $0.title == "Results" }
        XCTAssertTrue(first?.items.first?.id != second?.items.first?.id)
        XCTAssertEqual(first?.id, second?.id)
        XCTAssertEqual(first?.rows(of: 1).first?.id, second?.rows(of: 1).first?.id)
        model.open(.emoji)
        model.query = "he"
        let rows = model.sections[0].rows(of: 11).map(\.id)
        model.query = "sm"
        XCTAssertEqual(model.sections[0].rows(of: 11).first?.id, rows.first)
        XCTAssertEqual(Set(rows).count, rows.count)
        model.didHide()
    }
    @MainActor func testSelectionMovesAndWraps() throws {
        let services = LauncherFixture.services(), model = services.model
        model.willShow()
        let first = model.selection, count = model.sections.flatMap(\.items).count
        XCTAssertTrue(count > 3)
        _ = press(model, Key.down)
        XCTAssertTrue(model.selection != first)
        for _ in 1..<count { _ = press(model, Key.down) }
        XCTAssertEqual(model.selection, first)
        _ = press(model, Key.up)
        XCTAssertEqual(model.selection, model.sections.flatMap(\.items).last?.id)
        _ = press(model, Key.tab)
        XCTAssertEqual(model.tab, .files)
        _ = press(model, Key.tab, .shift)
        XCTAssertEqual(model.tab, .all)
        XCTAssertEqual(model.visibleTabs.count, 5, "Ask tab stays hidden until an AI provider is configured")
        services.preferences.chat.service = .local
        XCTAssertEqual(model.visibleTabs.count, 6, "Ask tab appears once an AI provider is configured")
        services.preferences.chat.service = nil
        model.open(.emoji)
        model.query = "fire"
        XCTAssertEqual(model.selectedItem?.id, "symbol:🔥")
        model.didHide()
        XCTAssertEqual(model.tab, .all)
        XCTAssertEqual(model.query, "")
    }
    @MainActor func testAliasFavouriteAndLearning() throws {
        let services = LauncherFixture.services(), model = services.model
        services.library.edit { $0.configure("dyno:calendar") { $0.alias = "zz"; $0.favourite = true } }
        services.catalogChanged()
        model.willShow()
        XCTAssertEqual(model.sections.first { $0.title == "Favourites" }?.items.map(\.id), ["dyno:calendar"])
        model.query = "zz"
        XCTAssertEqual(model.selectedItem?.id, "dyno:calendar")
        services.library.edit { $0.configure("dyno:calendar") { $0.hidden = true } }
        services.catalogChanged()
        model.reload(keepSelection: false)
        XCTAssertTrue(model.selectedItem?.id != "dyno:calendar")
        model.didHide()
    }
    @MainActor func testAnswersTimersAndSnippets() throws {
        let services = LauncherFixture.services(), model = services.model
        model.willShow()
        model.query = "12*(3+4)"
        XCTAssertEqual(model.selectedItem?.answer?.result, "84")
        model.query = "5 km in miles"
        XCTAssertTrue(model.selectedItem?.answer?.result.hasPrefix("3.1") == true)
        model.query = "timer 10 tea"
        XCTAssertEqual(model.selectedItem?.title, "Start a timer for 10 minutes")
        model.query = "sha256 hello"
        XCTAssertEqual(model.selectedItem?.title, "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        model.query = "qr https://github.com/SaryamTech/Dyno"
        XCTAssertEqual(model.selectedItem?.kind, "QR Code")
        XCTAssertNotNil(model.detail)
        model.query = "new snippet"
        model.performPrimary()
        return try finish(services)
    }
    @MainActor private func finish(_ services: LauncherServices) throws {
        let model = services.model
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        guard let form = model.pages.last?.form else { XCTFail("No snippet form"); return }
        form.change("name", to: "Sign-off")
        form.change("text", to: "Best wishes")
        form.change("keyword", to: "a b")
        form.send()
        XCTAssertNotNil(form.problem)
        form.change("keyword", to: ";bw")
        form.send()
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertTrue(services.library.library.snippets.contains { $0.keyword == ";bw" })
        model.didHide()
    }
    @MainActor func testSettingsSurviveInTheStateFileAndDamageStaysContained() throws {
        var state = SavedState()
        state.preferences.launcher.clipboardEnabled = true
        state.preferences.launcher.scriptsFolder = "/tmp/scripts"
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        XCTAssertEqual(try JSONDecoder().decode(SavedState.self, from: JSONSerialization.data(withJSONObject: object)).preferences.launcher, state.preferences.launcher)
        var preferences = object["preferences"] as! [String: Any]
        preferences["launcher"] = "damaged"
        preferences["islandWidth"] = 244
        object["preferences"] = preferences
        let read = try JSONDecoder().decode(SavedState.self, from: JSONSerialization.data(withJSONObject: object)).preferences
        XCTAssertFalse(read.launcher.clipboardEnabled)
        XCTAssertEqual(read.islandWidth, 244)
    }
    @MainActor func testScrollingTemporarilySuppressesHoverSelection() {
        let services = LauncherFixture.services(), model = services.model
        model.willShow(pointer: CGPoint(x: 10, y: 10))
        let rows = model.sections.flatMap(\.items).map(\.id)
        XCTAssertTrue(rows.count > 3)
        model.didScroll(at: ProcessInfo.processInfo.systemUptime)
        model.pointer(over: rows[2], at: CGPoint(x: 20, y: 20))
        XCTAssertEqual(model.selection, rows[0], "Active scroll keeps selection from jumping under the pointer")
        model.didScroll(at: 0)
        model.pointer(over: rows[2], at: CGPoint(x: 24, y: 20))
        XCTAssertEqual(model.selection, rows[2], "Pointer movement selects again after scrolling stops")
        model.didHide()
    }
    @MainActor func testLauncherPanelClipsToRoundedCorners() {
        let services = LauncherFixture.services()
        services.controller.show()
        defer { services.controller.hide() }
        let panel = NSApp.windows.first { $0.title == "Dyno Launcher" }
        XCTAssertNotNil(panel)
        let contentView = panel?.contentView
        XCTAssertEqual(contentView?.wantsLayer, true)
        XCTAssertEqual(contentView?.layer?.cornerRadius, 24)
        XCTAssertEqual(contentView?.layer?.cornerCurve, .continuous)
        XCTAssertEqual(contentView?.layer?.masksToBounds, true)
        XCTAssertEqual(contentView?.focusRingType, NSFocusRingType.none)
    }
    @MainActor func testCommandNumberSwitchesTabsBidirectionallyFromAnyPage() {
        let services = LauncherFixture.services(), model = services.model
        model.willShow()
        defer { model.didHide() }
        XCTAssertEqual(model.tab, .all)
        XCTAssertTrue(press(model, Key.digits[1], .command))
        XCTAssertEqual(model.tab, .files)
        XCTAssertTrue(press(model, Key.digits[0], .command))
        XCTAssertEqual(model.tab, .all, "Command+1 returns cleanly from Files to All")
        XCTAssertTrue(press(model, Key.digits[4], .command))
        XCTAssertEqual(model.tab, .emoji)
        XCTAssertTrue(press(model, Key.digits[2], .command))
        XCTAssertEqual(model.tab, .clipboard)
        XCTAssertTrue(press(model, Key.digits[0], .command))
        XCTAssertEqual(model.tab, .all)
        // Works even from a non-list sub-page like Launcher Settings.
        XCTAssertTrue(press(model, Key.comma, .command))
        XCTAssertEqual(model.pages.last?.title, "Launcher settings")
        XCTAssertTrue(press(model, Key.digits[1], .command))
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertEqual(model.tab, .files)
        XCTAssertTrue(press(model, Key.digits[0], .command))
        XCTAssertEqual(model.tab, .all)
        // Holding Command highlights tab numbers; holding Option highlights row numbers.
        model.modifiersChanged(.command)
        XCTAssertTrue(model.showsTabNumbers)
        XCTAssertFalse(model.showsNumbers)
        model.modifiersChanged(.option)
        XCTAssertTrue(model.showsNumbers)
        XCTAssertFalse(model.showsTabNumbers)
        model.modifiersChanged([])
    }
}

private struct EmptyPage: View { var body: some View { Color.clear } }
