import Darwin
import DynoCore
import Foundation
import Network

/// Live figures for the dashboard. It samples only between `start` and `stop`, so a closed island costs nothing.
@MainActor final class SystemMonitor: ObservableObject {
    struct Storage: Equatable { var available: UInt64; var total: UInt64 }

    /// Everything the dashboard shows, published together so that one sample is one update.
    struct Reading: Equatable {
        var cpu: CPUUsage?
        var memory: MemoryUsage?
        var received: Double?
        var sent: Double?
        var storage: Storage?
        var connection = "Network"
        var cpuHistory = SampleHistory(capacity: 60)
        var memoryHistory = SampleHistory(capacity: 60)
    }
    @Published private(set) var reading = Reading()
    private(set) var isRunning = false

    private var timer: Timer?
    private var path: NWPathMonitor?
    private var ticks: CPUTicks?
    private var counters: (value: NetworkCounters, at: TimeInterval)?
    private var stoppedAt = -Double.infinity
    private var storageCheckedAt = -Double.infinity
    private var sampling = false
    private let sampleQueue = DispatchQueue(label: "com.Saryam.Dyno.monitor", qos: .utility)
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let reset = uptime - stoppedAt > 3
        if reset {
            reading = Reading(storage: reading.storage, connection: reading.connection)
        }
        // Take the initial baseline + memory sample off the main thread so opening the island never blocks on sysctl/mach calls.
        let nowUptime = uptime
        sampleQueue.async { [weak self] in
            let initialTicks = reset ? Self.readTicks() : nil
            let initialCounters = reset ? Self.readCounters() : nil
            let memory = Self.readMemory()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.isRunning else { return }
                    if reset {
                        self.ticks = initialTicks
                        self.counters = initialCounters.map { ($0, nowUptime) }
                    }
                    if let memory {
                        var first = self.reading
                        first.memory = memory
                        first.memoryHistory.append(memory.fraction)
                        self.reading = first
                    }
                }
            }
        }
        checkStorage()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Load needs two readings. Take the second one early so the first number appears quickly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in if self?.reading.cpu == nil { self?.sample() } }
        let path = NWPathMonitor()
        path.pathUpdateHandler = { [weak self] path in
            let name = path.status != .satisfied ? "Offline" : path.usesInterfaceType(.wifi) ? "Wi-Fi" : path.usesInterfaceType(.wiredEthernet) ? "Ethernet" : "Network"
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.reading.connection != name { self?.reading.connection = name } } }
        }
        path.start(queue: sampleQueue)
        self.path = path
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        stoppedAt = uptime
        timer?.invalidate(); timer = nil
        path?.cancel(); path = nil
    }

    private func sample() {
        guard isRunning, !sampling else { return }
        sampling = true
        checkStorage()
        sampleQueue.async { [weak self] in
            let nowTicks = Self.readTicks()
            let memory = Self.readMemory()
            let nowCounters = Self.readCounters()
            let time = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.sampling = false
                    guard self.isRunning else { return }
                    var new = self.reading
                    if let nowTicks {
                        if let prev = self.ticks, let usage = nowTicks.usage(since: prev) {
                            new.cpu = usage
                            new.cpuHistory.append(usage.total)
                        }
                        self.ticks = nowTicks
                    }
                    if let memory {
                        new.memory = memory
                        new.memoryHistory.append(memory.fraction)
                    }
                    if let nowCounters {
                        if let prev = self.counters {
                            let rate = nowCounters.rate(since: prev.value, seconds: time - prev.at)
                            new.received = rate.received
                            new.sent = rate.sent
                        }
                        self.counters = (nowCounters, time)
                    }
                    if new != self.reading { self.reading = new }
                }
            }
        }
    }

    private func checkStorage() {
        guard uptime - storageCheckedAt > 30 else { return }
        storageCheckedAt = uptime
        // Finder's “available” figure includes space macOS can free by itself. Asking for it can take a while.
        Task.detached(priority: .utility) {
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
            guard let values = try? URL(fileURLWithPath: "/System/Volumes/Data").resourceValues(forKeys: keys),
                  let available = values.volumeAvailableCapacityForImportantUsage, let total = values.volumeTotalCapacity else { return }
            let storage = Storage(available: UInt64(max(0, available)), total: UInt64(max(0, total)))
            await MainActor.run { [weak self] in if self?.reading.storage != storage { self?.reading.storage = storage } }
        }
    }

    // MARK: Kernel readings

    nonisolated static func readTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard status == KERN_SUCCESS else { return nil }
        return CPUTicks(user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
    }

    nonisolated static func readMemory() -> MemoryUsage? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard status == KERN_SUCCESS else { return nil }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        var level: Int32 = 1
        size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return MemoryUsage(pageSize: UInt64(vm_kernel_page_size), internalPages: UInt64(info.internal_page_count), purgeablePages: UInt64(info.purgeable_count),
                           wiredPages: UInt64(info.wire_count), compressorPages: UInt64(info.compressor_page_count), externalPages: UInt64(info.external_page_count),
                           total: ProcessInfo.processInfo.physicalMemory, swapUsed: swap.xsu_used, pressure: MemoryPressure(rawValue: Int(level)) ?? .normal)
    }

    /// Adds up the Mac's own interfaces (en…). VPN tunnels run on top of these and would be counted twice.
    nonisolated static func readCounters() -> NetworkCounters? {
        InterfaceNameCache.shared.readCounters()
    }

    #if DYNO_HOSTED
    /// Fixed figures for design rendering.
    func preview() {
        stop()
        isRunning = true
        var new = Reading()
        new.cpu = CPUUsage(user: 0.17, system: 0.06)
        new.memory = MemoryUsage(pageSize: 1 << 20, internalPages: 7900, purgeablePages: 100, wiredPages: 2100, compressorPages: 1500, externalPages: 4200, total: 18 << 30, swapUsed: 0, pressure: .normal)
        new.received = 1_240_000; new.sent = 86_000; new.connection = "Wi-Fi"
        new.storage = Storage(available: 186_000_000_000, total: 494_000_000_000)
        for index in 0..<60 {
            let time = Double(index)
            new.cpuHistory.append(0.2 + 0.08 * sin(time / 4) + 0.05 * sin(time * 1.7) + (index > 38 && index < 44 ? 0.25 : 0))
            new.memoryHistory.append(0.6 + 0.02 * sin(time / 9))
        }
        reading = new
    }
    #endif
}

private final class InterfaceNameCache: @unchecked Sendable {
    static let shared = InterfaceNameCache()
    private let lock = NSLock()
    private var cache: [UInt32: Bool] = [:]
    private var buffer: [UInt8] = []

    func isEn(_ index: UInt32) -> Bool {
        if let cached = cache[index] { return cached }
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        let match = if_indextoname(index, &name) != nil && name[0] == CChar(UInt8(ascii: "e")) && name[1] == CChar(UInt8(ascii: "n"))
        cache[index] = match
        return match
    }

    func readCounters() -> NetworkCounters? {
        lock.withLock {
            var query: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
            var length = buffer.count
            if length == 0 || sysctl(&query, UInt32(query.count), &buffer, &length, nil, 0) != 0 {
                length = 0
                guard sysctl(&query, UInt32(query.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
                if buffer.count < length + 4096 { buffer = [UInt8](repeating: 0, count: length + 4096) }
                length = buffer.count
                guard sysctl(&query, UInt32(query.count), &buffer, &length, nil, 0) == 0 else { return nil }
            }
            var total = NetworkCounters(received: 0, sent: 0)
            buffer.withUnsafeBytes { bytes in
                var offset = 0
                while offset + MemoryLayout<if_msghdr>.size <= length {
                    let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                    guard header.ifm_msglen > 0 else { break }
                    if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                        let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                        if isEn(UInt32(message.ifm_index)) {
                            total.received &+= message.ifm_data.ifi_ibytes
                            total.sent &+= message.ifm_data.ifi_obytes
                        }
                    }
                    offset += Int(header.ifm_msglen)
                }
            }
            return total
        }
    }
}
