import Combine
import DynoCore
import Foundation

@objcMembers final class SystemMonitorTests: DynoTestCase {
    @MainActor func testSamplesOnlyWhileRunning() async throws {
        let monitor = SystemMonitor()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(monitor.reading.cpuHistory.values.isEmpty && monitor.reading.memory == nil, "Sampled before it was visible")
        monitor.start()
        try await Task.sleep(for: .milliseconds(1700))
        monitor.stop()
        let collected = monitor.reading.cpuHistory.values.count
        XCTAssertTrue(collected >= 1 && monitor.reading.received != nil, "No samples while visible")
        try await Task.sleep(for: .milliseconds(1300))
        XCTAssertEqual(monitor.reading.cpuHistory.values.count, collected, "Kept sampling after it was hidden")
    }
    @MainActor func testOneSampleIsOneUpdate() async throws {
        let monitor = SystemMonitor()
        var updates = 0
        let watching = monitor.objectWillChange.sink { updates += 1 }
        monitor.start()
        try await Task.sleep(for: .milliseconds(700))
        updates = 0
        try await Task.sleep(for: .milliseconds(2100))
        monitor.stop()
        watching.cancel()
        XCTAssertTrue((1...3).contains(updates), "\(updates) updates in two seconds")
    }
    @MainActor func testMemoryAgreesWithTheSystemsOwnReport() async throws {
        // vm_stat reports the same kernel counters; allow for pages moving between the two readings.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/vm_stat")
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        func pages(_ label: String) -> Double {
            text.split(separator: "\n").first { $0.hasPrefix(label) }.flatMap { Double($0.split(separator: ":")[1].trimmingCharacters(in: CharacterSet(charactersIn: " ."))) } ?? .nan
        }
        let expected = (pages("Anonymous pages") - pages("Pages purgeable") + pages("Pages wired down") + pages("Pages occupied by compressor")) * Double(vm_kernel_page_size)
        let used = Double(SystemMonitor.readMemory()?.used ?? 0)
        XCTAssertEqual(used / expected, 1, accuracy: 0.05)
    }
}

@objcMembers final class StoreTimeTests: DynoTestCase {
    @MainActor private func store() -> DynoStore {
        let store = DynoStore(preview: true)
        store.state.preferences.onboardingComplete = true
        store.state.preferences.acceptedLegalVersion = LegalDocuments.configuration.version
        store.calendar.integrationsEnabled = false
        return store
    }
    @MainActor func testOverviewAlwaysLeadsBackToTheDashboard() {
        let store = store()
        store.showingControls = true
        XCTAssertEqual(store.islandLayout, .controls)
        store.tab = .overview
        XCTAssertEqual(store.islandLayout, .glance, "The tab was already chosen")
        store.showingControls = true
        store.tab = .focus
        store.tab = .overview
        XCTAssertEqual(store.islandLayout, .glance)
    }
    /// Setting the time redraws everything, so it only moves when something on the screen shows it.
    @MainActor func testTheShownTimeMovesOnlyWhenItIsNeeded() {
        let store = store(), start = Date(timeIntervalSince1970: 1_800_000_000) // The start of a minute.
        store.now = start
        store.tick(start.addingTimeInterval(200))
        XCTAssertEqual(store.now, start, "Closed")
        XCTAssertTrue(store.tickInterval >= 10)
        store.expanded = true
        XCTAssertEqual(store.tickInterval, 1)
        store.now = start
        store.tick(start.addingTimeInterval(30))
        XCTAssertEqual(store.now, start, "The dashboard shows minutes")
        store.tick(start.addingTimeInterval(61))
        XCTAssertEqual(store.now, start.addingTimeInterval(61))
        store.expanded = false
        store.state.timers = [Countdown(name: "Tea", duration: 300)]
        store.state.timers[0].start(at: start)
        XCTAssertEqual(store.tickInterval, 1, "A running timer is on the closed island")
        store.tick(start.addingTimeInterval(62))
        XCTAssertEqual(store.now, start.addingTimeInterval(62))
    }
    /// The Mac may sleep through the end of a timer and of a focus phase.
    @MainActor func testClocksThatRanOutDuringSleepFinishOnTheNextTick() {
        let store = store(), start = Date(timeIntervalSince1970: 1_800_000_000)
        store.state.timers = [Countdown(name: "Tea", duration: 300)]
        store.state.timers[0].start(at: start)
        store.state.focus.toggle(at: start)
        store.tick(start.addingTimeInterval(1))
        XCTAssertTrue(store.state.timers[0].isRunning && store.state.focus.clock.isRunning)
        store.tick(start.addingTimeInterval(8 * 3600))
        XCTAssertTrue(store.state.timers[0].completed)
        XCTAssertEqual(store.state.focus.history.count, 1)
        XCTAssertTrue(store.state.focus.phase != .work)
    }
    @MainActor func testUnchangedReadingsAreNotPublished() {
        let system = SystemService()
        system.refresh()
        var updates = 0
        let watching = system.objectWillChange.sink { updates += 1 }
        for _ in 0..<5 { system.refresh() }
        watching.cancel()
        XCTAssertTrue(updates <= 1, "\(updates) updates without a change")
    }
}
