import Foundation

/// Cumulative processor time since boot, in ticks. The kernel's counters are 32 bits wide and wrap.
public struct CPUTicks: Equatable, Sendable {
    public var user, system, idle, nice: UInt32
    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user; self.system = system; self.idle = idle; self.nice = nice
    }
    public func usage(since earlier: CPUTicks) -> CPUUsage? {
        let user = Double(user &- earlier.user) + Double(nice &- earlier.nice)
        let system = Double(system &- earlier.system)
        let all = user + system + Double(idle &- earlier.idle)
        guard all > 0 else { return nil }
        return CPUUsage(user: user / all, system: system / all)
    }
}

public struct CPUUsage: Equatable, Sendable {
    public var user, system: Double
    public init(user: Double, system: Double) { self.user = user; self.system = system }
    public var total: Double { user + system }
}

public enum MemoryPressure: Int, Sendable {
    case normal = 1, warning = 2, critical = 4
    public var label: String {
        switch self { case .normal: return "Normal"; case .warning: return "Elevated"; case .critical: return "Critical" }
    }
}

/// Uses Activity Monitor's definition: Memory Used is App Memory plus Wired plus Compressed. File cache is reported separately, because macOS gives it back on demand.
public struct MemoryUsage: Equatable, Sendable {
    public var app, wired, compressed, cached, total, swapUsed: UInt64
    public var pressure: MemoryPressure
    public init(pageSize: UInt64, internalPages: UInt64, purgeablePages: UInt64, wiredPages: UInt64, compressorPages: UInt64, externalPages: UInt64, total: UInt64, swapUsed: UInt64, pressure: MemoryPressure) {
        app = (internalPages > purgeablePages ? internalPages - purgeablePages : 0) * pageSize
        wired = wiredPages * pageSize
        compressed = compressorPages * pageSize
        cached = (externalPages + purgeablePages) * pageSize
        self.total = total
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
    public var used: UInt64 { app + wired + compressed }
    public var fraction: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
}

public struct NetworkCounters: Equatable, Sendable {
    public var received, sent: UInt64
    public init(received: UInt64, sent: UInt64) { self.received = received; self.sent = sent }
    /// Bytes per second. A counter that went backwards (an interface was removed) counts as no traffic.
    public func rate(since earlier: NetworkCounters, seconds: TimeInterval) -> (received: Double, sent: Double) {
        guard seconds > 0 else { return (0, 0) }
        func delta(_ now: UInt64, _ before: UInt64) -> Double { now >= before ? Double(now - before) / seconds : 0 }
        return (delta(received, earlier.received), delta(sent, earlier.sent))
    }
}

public struct SampleHistory: Equatable, Sendable {
    public let capacity: Int
    public private(set) var values: [Double] = []
    public init(capacity: Int) { self.capacity = max(1, capacity) }
    public mutating func append(_ value: Double) {
        values.append(value)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
    public mutating func removeAll() { values.removeAll() }
}

/// Memory is counted in powers of 1024 like Activity Monitor; storage and transfer in powers of 1000 like Finder.
public enum ByteText {
    public static func memory(_ bytes: UInt64) -> String { scaled(Double(bytes), base: 1024, smallest: 2) }
    public static func storage(_ bytes: UInt64) -> String { scaled(Double(bytes), base: 1000, smallest: 1) }
    public static func rate(_ bytesPerSecond: Double) -> String { scaled(max(0, bytesPerSecond), base: 1000, smallest: 1) + "/s" }

    private static func scaled(_ bytes: Double, base: Double, smallest: Int) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var value = bytes
        var unit = 0
        while unit < units.count - 1, unit < smallest || value.rounded() >= base { value /= base; unit += 1 }
        if unit >= 2, value < 100 { value = (value * 10).rounded() / 10 }
        let decimals = unit >= 2 && value < 100 && value != value.rounded() ? 1 : 0
        return String(format: "%.\(decimals)f %@", value, units[unit])
    }
}
