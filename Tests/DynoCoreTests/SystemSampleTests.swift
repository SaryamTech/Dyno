import Foundation
@testable import DynoCore

@objcMembers final class SystemSampleTests: DynoTestCase {
    func testCPUUsageIsTheBusyShareSinceTheLastSample() {
        let first = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let second = CPUTicks(user: 130, system: 60, idle: 910, nice: 0)
        XCTAssertEqual(second.usage(since: first)?.total ?? -1, 0.4, accuracy: 0.0001)
        XCTAssertEqual(second.usage(since: first)?.user ?? -1, 0.3, accuracy: 0.0001)
        XCTAssertEqual(second.usage(since: first)?.system ?? -1, 0.1, accuracy: 0.0001)
    }
    func testCPUUsageNeedsElapsedTicks() {
        let ticks = CPUTicks(user: 1, system: 1, idle: 1, nice: 0)
        XCTAssertNil(ticks.usage(since: ticks))
    }
    func testCPUCountersMayWrapAround() {
        let first = CPUTicks(user: .max - 9, system: 0, idle: 0, nice: 0)
        let second = CPUTicks(user: 10, system: 0, idle: 20, nice: 0)
        XCTAssertEqual(second.usage(since: first)?.total ?? -1, 0.5, accuracy: 0.0001)
    }
    func testMemoryUsedMatchesActivityMonitorsDefinition() {
        // Activity Monitor: Memory Used = App Memory + Wired + Compressed, and App Memory excludes purgeable pages.
        let memory = MemoryUsage(pageSize: 1000, internalPages: 500, purgeablePages: 100, wiredPages: 200, compressorPages: 50, externalPages: 300, total: 2_000_000, swapUsed: 0, pressure: .normal)
        XCTAssertEqual(memory.app, 400_000)
        XCTAssertEqual(memory.used, 650_000)
        XCTAssertEqual(memory.cached, 400_000)
        XCTAssertEqual(memory.fraction, 0.325, accuracy: 0.0001)
    }
    func testMemoryNeverUnderflowsOrExceedsTheTotal() {
        let memory = MemoryUsage(pageSize: 1000, internalPages: 5, purgeablePages: 100, wiredPages: 900, compressorPages: 900, externalPages: 0, total: 1_000_000, swapUsed: 0, pressure: .critical)
        XCTAssertEqual(memory.app, 0)
        XCTAssertEqual(memory.fraction, 1)
    }
    func testNetworkRateUsesElapsedTimeAndIgnoresCounterResets() {
        let first = NetworkCounters(received: 1000, sent: 500)
        let rate = NetworkCounters(received: 5000, sent: 500).rate(since: first, seconds: 2)
        XCTAssertEqual(rate.received, 2000, accuracy: 0.01)
        XCTAssertEqual(rate.sent, 0, accuracy: 0.01)
        XCTAssertEqual(NetworkCounters(received: 10, sent: 10).rate(since: first, seconds: 1).received, 0, accuracy: 0.01)
        XCTAssertEqual(first.rate(since: first, seconds: 0).received, 0, accuracy: 0.01)
    }
    func testHistoryKeepsOnlyTheNewestSamples() {
        var history = SampleHistory(capacity: 3)
        for value in [1.0, 2, 3, 4] { history.append(value) }
        XCTAssertEqual(history.values, [2, 3, 4])
        history.removeAll()
        XCTAssertEqual(history.values, [])
    }
    func testByteTextUsesMemoryAndTransferConventions() {
        XCTAssertEqual(ByteText.memory(18 * 1024 * 1024 * 1024), "18 GB")
        XCTAssertEqual(ByteText.memory(UInt64(11.25 * 1024 * 1024 * 1024)), "11.3 GB")
        XCTAssertEqual(ByteText.rate(0), "0 KB/s")
        XCTAssertEqual(ByteText.rate(1_250_000), "1.3 MB/s")
        XCTAssertEqual(ByteText.rate(45_400), "45 KB/s")
        XCTAssertEqual(ByteText.storage(460_000_000_000), "460 GB")
        XCTAssertEqual(ByteText.storage(1_500_000_000_000), "1.5 TB")
    }
}
