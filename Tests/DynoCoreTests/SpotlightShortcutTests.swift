import CoreGraphics
import DynoCore
import Foundation

@objcMembers final class SpotlightShortcutTests: DynoTestCase {
    private let commandSpace = KeyCombination(key: 49, modifiers: [.command])
    private let first = RunningCopy(process: 1, started: 1), second = RunningCopy(process: 2, started: 2)
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("spotlight-\(UUID().uuidString)/record.json")
    private var running: Set<Int32> = [1, 2]
    private func claims(_ system: StandInHotkeys) -> SpotlightClaims { SpotlightClaims(system: system, file: file) { [unowned self] in running.contains($0.process) } }
    private func remove() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    func testOnlyTheShortcutWithTheSameKeysClashes() {
        let system = StandInHotkeys(), claims = claims(system)
        XCTAssertEqual(claims.clashes(with: commandSpace), [.search])
        XCTAssertEqual(claims.clashes(with: KeyCombination(key: 49, modifiers: [.command, .option])), [.finderWindow])
        XCTAssertEqual(claims.clashes(with: KeyCombination(key: 49, modifiers: [.option, .shift])), [])
        XCTAssertEqual(claims.clashes(with: nil), [])
        // The keys set on this Mac count, not the usual ones.
        system.keys[.search] = KeyCombination(key: 49, modifiers: [.option, .shift])
        XCTAssertEqual(claims.clashes(with: commandSpace), [])
        XCTAssertEqual(claims.clashes(with: KeyCombination(key: 49, modifiers: [.option, .shift])), [.search])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "Looking leaves no file")
    }
    func testOffWhileNeededAndBackOnAfterwards() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        XCTAssertTrue(try claims.update(first, needs: [.search]))
        XCTAssertEqual(system.on, [.finderWindow])
        XCTAssertEqual(claims.clashes(with: commandSpace), [.search], "Still the one Dyno is dealing with")
        try claims.update(first, needs: [])
        XCTAssertEqual(system.on, [.search, .finderWindow])
        XCTAssertEqual(system.changes, ["search off", "search on"])
        XCTAssertEqual(try Data(contentsOf: file), Data(), "Nothing left to undo")
    }
    func testNothingHappensWithoutAClash() throws {
        let system = StandInHotkeys()
        XCTAssertTrue(try claims(system).update(first, needs: []))
        XCTAssertEqual(system.changes, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
    func testWhatTheUserSwitchedOffStaysOff() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        system.on.remove(.search); system.savedAsOff = [.search]
        XCTAssertEqual(claims.clashes(with: commandSpace), [])
        try claims.update(first, needs: [.search])
        try claims.update(first, needs: [])
        XCTAssertEqual(system.changes, [])
        // Off, but not in the saved settings: something else did it, and it is not Dyno's to undo either.
        system.savedAsOff = []
        try claims.update(first, needs: [.search])
        try claims.update(first, needs: [])
        XCTAssertEqual(system.changes, [])
    }
    func testSwitchedOffByTheUserMeanwhile() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        try claims.update(first, needs: [.search])
        system.savedAsOff = [.search]
        XCTAssertEqual(claims.clashes(with: commandSpace), [])
        try claims.update(first, needs: [])
        XCTAssertFalse(system.isOn(.search))
        XCTAssertEqual(try Data(contentsOf: file), Data())
    }
    func testAnotherShortcutGivesTheFirstOneBack() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        try claims.update(first, needs: [.search])
        try claims.update(first, needs: [.finderWindow])
        XCTAssertEqual(system.on, [.search])
        try claims.update(first, needs: [])
        XCTAssertEqual(system.on, [.search, .finderWindow])
    }
    func testSwitchedOnByMacOSItGoesOffAgain() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        try claims.update(first, needs: [.search])
        system.on.insert(.search)
        XCTAssertTrue(try claims.update(first, needs: [.search]))
        XCTAssertFalse(system.isOn(.search))
        try claims.update(first, needs: [])
        XCTAssertTrue(system.isOn(.search))
    }
    func testAfterACrashTheNextStartOrTheHelperCleansUp() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        try claims.update(first, needs: [.search])
        running = [2]
        try claims.update(second, needs: [])
        XCTAssertTrue(system.isOn(.search), "A copy that does not need it, started after the crash")

        running = [1, 2]
        try claims.update(first, needs: [.search])
        running = [2]
        try claims.update(second, needs: [.search])
        XCTAssertFalse(system.isOn(.search), "A copy that needs it takes over")
        try claims.update(second, needs: [])
        XCTAssertTrue(system.isOn(.search), "and still knows that it was on before the crash")

        try claims.update(first, needs: [.search])
        try claims.update(first, needs: [])
        XCTAssertTrue(system.isOn(.search), "The helper speaks for the copy that ended")
    }
    func testAProcessWithTheSameNumberIsAnotherCopy() throws {
        let this = RunningCopy(process: getpid())
        XCTAssertEqual(this?.isRunning, true)
        XCTAssertFalse(RunningCopy(process: getpid(), started: 1).isRunning)
        XCTAssertNil(RunningCopy(process: -1))
    }
    func testTwoCopiesShareIt() throws {
        defer { remove() }
        let system = StandInHotkeys(), one = claims(system), other = claims(system)
        try one.update(first, needs: [.search])
        try other.update(second, needs: [.search])
        XCTAssertEqual(system.changes, ["search off"])
        try other.update(second, needs: [])
        XCTAssertFalse(system.isOn(.search), "The first copy still needs it")
        try other.update(second, needs: [.search])
        try one.update(first, needs: [])
        XCTAssertFalse(system.isOn(.search), "The second copy still needs it")
        try other.update(second, needs: [])
        XCTAssertTrue(system.isOn(.search))
        XCTAssertEqual(system.changes, ["search off", "search on"])
    }
    func testRefusalIsReportedAndLeavesNothingToUndo() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        system.refuses = true
        XCTAssertFalse(try claims.update(first, needs: [.search]))
        XCTAssertTrue(system.isOn(.search))
        try claims.update(first, needs: [])
        XCTAssertEqual(try Data(contentsOf: file), Data())
    }
    func testNothingIsSwitchedOffWithoutARecord() throws {
        defer { remove() }
        let system = StandInHotkeys()
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        do { try claims(system).update(first, needs: [.search]); XCTFail("The file cannot be written") } catch {}
        XCTAssertEqual(system.changes, [])
    }
    func testADamagedRecordGivesEverythingBack() throws {
        defer { remove() }
        let system = StandInHotkeys(), claims = claims(system)
        try claims.update(first, needs: [.search])
        try Data("{\"turned".utf8).write(to: file)
        try claims.update(first, needs: [])
        XCTAssertEqual(system.on, [.search, .finderWindow])
    }
    func testKeysAsMacOSStoresThem() {
        XCTAssertEqual(KeyCombination(key: 49, eventFlags: CGEventFlags(rawValue: 0x100000)), commandSpace)
        XCTAssertEqual(KeyCombination(key: 49, eventFlags: CGEventFlags(rawValue: 0x180000))?.text, "⌥⌘Space")
        // Fn is not a key Dyno can use.
        XCTAssertNil(KeyCombination(key: 49, eventFlags: [.maskCommand, .maskSecondaryFn]))
        XCTAssertEqual(KeyCombination(key: 96, eventFlags: [.maskCommand, .maskSecondaryFn])?.text, "⌘F5")
    }
}
