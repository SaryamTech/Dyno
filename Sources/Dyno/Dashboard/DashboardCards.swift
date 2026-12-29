import DynoCore
import SwiftUI

struct DashboardTile<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).dynoSurface()
            .accessibilityElement(children: .combine)
    }
}

struct DashboardLabel: View {
    let title: String
    var body: some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .semibold, design: .rounded)).tracking(1.1).foregroundStyle(DynoPalette.secondary).lineLimit(1)
    }
}

struct DashboardStrip: View {
    @Environment(\.dynoAccent) private var accent
    let symbol, title, detail: String
    /// Without the accent: red rain would look like a warning.
    var isNeutral = false
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(isNeutral ? DynoPalette.ink : accent.color).frame(width: 20)
            Text(title).font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).layoutPriority(1)
            Spacer(minLength: 4)
            Text(detail).font(.system(size: 11)).foregroundStyle(DynoPalette.secondary).lineLimit(1)
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynoSurface().contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One measure over the last minute, always drawn from 0 to 100% so a quiet Mac looks quiet.
struct Sparkline: View {
    @Environment(\.dynoAccent) private var accent
    let history: SampleHistory
    @Binding var inspected: Int?

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(DynoPalette.hairline).frame(height: 1)
            SparklineArea(history: history).fill(accent.color.opacity(0.13))
            SparklineLine(history: history).stroke(accent.color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if let inspected, history.values.indices.contains(inspected) {
                SparklineInspector(history: history, inspected: inspected, accent: accent.color)
            }
        }
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { geometry in
                Color.clear.onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let slot = Int((location.x / max(1, geometry.size.width) * CGFloat(history.capacity - 1)).rounded()) - (history.capacity - history.values.count)
                        let next = history.values.indices.contains(slot) ? slot : nil
                        if inspected != next { inspected = next }
                    case .ended:
                        if inspected != nil { inspected = nil }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private func sparklinePoints(for history: SampleHistory, in rect: CGRect) -> [CGPoint] {
    let step = rect.width / CGFloat(history.capacity - 1)
    let start = history.capacity - history.values.count
    return history.values.enumerated().map { index, value in
        CGPoint(x: rect.minX + CGFloat(start + index) * step, y: rect.minY + 1.5 + (rect.height - 3) * CGFloat(1 - min(1, max(0, value))))
    }
}

private struct SparklineArea: Shape {
    let history: SampleHistory
    func path(in rect: CGRect) -> Path {
        let points = sparklinePoints(for: history, in: rect)
        guard points.count > 1, let first = points.first, let last = points.last else { return Path() }
        var path = Path()
        path.addLines(points)
        path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
        path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct SparklineLine: Shape {
    let history: SampleHistory
    func path(in rect: CGRect) -> Path {
        let points = sparklinePoints(for: history, in: rect)
        guard points.count > 1 else { return Path() }
        var path = Path()
        path.addLines(points)
        return path
    }
}

private struct SparklineInspector: View {
    let history: SampleHistory
    let inspected: Int
    let accent: Color
    var body: some View {
        GeometryReader { geometry in
            let points = sparklinePoints(for: history, in: CGRect(origin: .zero, size: geometry.size))
            if points.indices.contains(inspected) {
                let p = points[inspected]
                Rectangle().fill(DynoPalette.ink.opacity(0.35)).frame(width: 1, height: geometry.size.height).position(x: p.x, y: geometry.size.height / 2)
                Circle().fill(accent).overlay(Circle().strokeBorder(DynoPalette.canvas, lineWidth: 2)).frame(width: 8, height: 8).position(p)
            }
        }
    }
}

private struct HistoryCard: View {
    let title: String
    let value: Double?
    let detail: String
    let history: SampleHistory
    let explanation: String
    /// A problem to point out, or a quiet note when there is none.
    var status: (level: HealthLevel, text: String)?
    var note = ""
    @State private var inspected: Int?

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
    var body: some View {
        DashboardTile {
            HStack(alignment: .firstTextBaseline) {
                DashboardLabel(title: title)
                Spacer(minLength: 4)
                if let inspected, history.values.indices.contains(inspected) {
                    Text("\(history.values.count - 1 - inspected) s ago").font(.system(size: 10)).foregroundStyle(DynoPalette.secondary)
                } else if let status {
                    HStack(spacing: 3) { HealthMark(level: status.level); Text(status.text).font(.system(size: 10, weight: .medium)) }
                } else { Text(note).font(.system(size: 10)).foregroundStyle(DynoPalette.secondary) }
            }.frame(height: 13) // The same with and without a note, so that two cards side by side line up.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text((inspected.flatMap { history.values.indices.contains($0) ? history.values[$0] : nil } ?? value).map(percent) ?? "–")
                    .font(.system(size: 26, weight: .light, design: .rounded)).monospacedDigit()
                Text(detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(DynoPalette.secondary).lineLimit(1)
            }.padding(.top, 1)
            Sparkline(history: history, inspected: $inspected).padding(.top, 5)
        }.help(explanation)
    }
}

/// The figures of this Mac. Only this part of the dashboard follows the monitor, and each card is redrawn only when its own figures change.
struct DashboardMeters: View {
    @ObservedObject var monitor: SystemMonitor
    var body: some View {
        let reading = monitor.reading
        HStack(spacing: 10) {
            LoadCard(cpu: reading.cpu, history: reading.cpuHistory).equatable()
            MemoryCard(memory: reading.memory, history: reading.memoryHistory).equatable()
        }.frame(height: 126)
        HStack(spacing: 10) {
            StorageTile(storage: reading.storage).equatable()
            NetworkTile(connection: reading.connection, received: reading.received, sent: reading.sent).equatable()
            BatteryTile()
        }.frame(height: 72)
    }
}

private struct LoadCard: View, Equatable {
    let cpu: CPUUsage?
    let history: SampleHistory
    var body: some View {
        HistoryCard(title: "Processor", value: cpu?.total,
                    detail: cpu.map { "\(Int(($0.user * 100).rounded()))% user · \(Int(($0.system * 100).rounded()))% system" } ?? "Measuring…",
                    history: history, explanation: "Share of all processor cores in use over the last minute. 100% means every core is busy.")
    }
}

private struct MemoryCard: View, Equatable {
    let memory: MemoryUsage?
    let history: SampleHistory
    var body: some View {
        HistoryCard(title: "Memory used", value: memory?.fraction,
                    detail: memory.map { "\(ByteText.memory($0.used)) of \(ByteText.memory($0.total))" } ?? "Measuring…",
                    history: history, explanation: explanation, status: memory?.pressure == .normal ? nil : memory.map { ($0.pressure == .critical ? .critical : .warning, "\($0.pressure.label) pressure") }, note: memory == nil ? "" : "Pressure normal")
    }
    private var explanation: String {
        guard let memory else { return "" }
        return """
        Same definition as Activity Monitor’s Memory Used: app memory, wired and compressed.
        App \(ByteText.memory(memory.app)) · Wired \(ByteText.memory(memory.wired)) · Compressed \(ByteText.memory(memory.compressed))
        Cached files \(ByteText.memory(memory.cached)) (not counted as used) · Swap \(ByteText.memory(memory.swapUsed))
        """
    }
}

/// How much attention a figure needs. Normal figures stay neutral; only problems get a colour, and always a symbol too.
enum HealthLevel: Equatable {
    case normal, warning, critical
    var color: Color { self == .critical ? DynoPalette.critical : self == .warning ? DynoPalette.warning : DynoPalette.ink.opacity(0.55) }
    static func storage(available: UInt64, total: UInt64) -> HealthLevel {
        let free = Double(available) / Double(max(1, total))
        return free < 0.04 ? .critical : free < 0.1 ? .warning : .normal
    }
    static func battery(_ percent: Int, charging: Bool) -> HealthLevel { charging || percent > 20 ? .normal : percent <= 10 ? .critical : .warning }
}

private struct HealthMark: View {
    let level: HealthLevel
    var body: some View {
        if level != .normal { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(level.color).accessibilityHidden(true) }
    }
}

private struct StorageTile: View, Equatable {
    let storage: SystemMonitor.Storage?
    var body: some View {
        let used = storage.map { 1 - Double($0.available) / Double(max(1, $0.total)) }
        let level = storage.map { HealthLevel.storage(available: $0.available, total: $0.total) } ?? .normal
        DashboardTile {
            HStack(spacing: 4) { DashboardLabel(title: "Storage"); Spacer(minLength: 0); HealthMark(level: level) }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(used.map { "\(Int(($0 * 100).rounded()))% used" } ?? "–").font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit().layoutPriority(1)
                Spacer(minLength: 0)
                Text(storage.map { "\(ByteText.storage($0.available)) free" } ?? "").font(.system(size: 11)).monospacedDigit().foregroundStyle(DynoPalette.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(.top, 3)
            Spacer(minLength: 0)
            LevelBar(fraction: used ?? 0, level: level)
        }.help(storage.map { "\(level == .normal ? "" : "Almost full. ")\(ByteText.storage($0.available)) available of \(ByteText.storage($0.total)), counted like Finder, including space macOS can free." } ?? "")
    }
}

private struct NetworkTile: View, Equatable {
    let connection: String
    let received, sent: Double?
    var body: some View {
        DashboardTile {
            DashboardLabel(title: connection)
            VStack(alignment: .leading, spacing: 1) {
                rate("arrow.down", received, "Receiving")
                rate("arrow.up", sent, "Sending")
            }.padding(.top, 3)
        }.help("Traffic of this Mac’s Wi-Fi and Ethernet connections.")
    }
    private func rate(_ symbol: String, _ value: Double?, _ label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(DynoPalette.secondary).frame(width: 10)
            Text(value.map(ByteText.rate) ?? "–").font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1)
        }.accessibilityElement().accessibilityLabel("\(label) \(value.map(ByteText.rate) ?? "unknown")")
    }
}

private struct BatteryTile: View {
    @EnvironmentObject private var system: SystemService
    var body: some View {
        let level = system.battery.map { HealthLevel.battery($0, charging: system.charging) } ?? .normal
        DashboardTile {
            HStack(spacing: 4) { DashboardLabel(title: system.battery == nil ? "Power" : "Battery"); Spacer(minLength: 0); HealthMark(level: level) }
            HStack(spacing: 5) {
                Text(system.battery.map { "\($0)%" } ?? "Mains").font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit()
                if system.charging { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(DynoPalette.secondary).accessibilityLabel("Connected to power") }
            }.padding(.top, 3)
            Spacer(minLength: 0)
            if let battery = system.battery { LevelBar(fraction: Double(battery) / 100, level: level) }
        }.help(system.battery == nil ? "This Mac has no battery." : system.charging ? "Connected to power" : level == .normal ? "Running on battery" : "Running low on battery")
    }
}

private struct LevelBar: View {
    let fraction: Double
    let level: HealthLevel
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(DynoPalette.ink.opacity(0.12))
            BarFillShape(fraction: fraction).fill(level.color)
        }
        .frame(height: 4).accessibilityHidden(true)
    }
}

private struct BarFillShape: Shape {
    let fraction: Double
    func path(in rect: CGRect) -> Path {
        let width = max(4, rect.width * min(1, max(0, fraction)))
        return Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height), cornerRadius: rect.height / 2)
    }
}
