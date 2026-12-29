import AppKit
import AVFoundation
import Charts
import DynoCore
import SwiftUI

@MainActor final class FocusMetronome {
    private var timer: Timer?
    private var player: AVAudioPlayer?
    private var currentBPM = 0

    func configure(enabled: Bool, bpm: Int) {
        let bpm = min(120, max(40, bpm))
        guard enabled else {
            timer?.invalidate(); timer = nil; currentBPM = 0
            player?.stop()
            return
        }
        guard currentBPM != bpm || timer == nil else { return }
        timer?.invalidate()
        currentBPM = bpm
        if player == nil {
            player = try? AVAudioPlayer(data: Self.clickData())
            player?.volume = 0.12
            player?.prepareToPlay()
        }
        let timer = Timer(timeInterval: 60 / Double(bpm), repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.player?.currentTime = 0
                self?.player?.play()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    private static func clickData() -> Data {
        let samples = 1323
        var data = Data()
        func text(_ value: String) { data.append(Data(value.utf8)) }
        func integer<Value: FixedWidthInteger>(_ value: Value) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        text("RIFF"); integer(UInt32(36 + samples * 2)); text("WAVEfmt ")
        integer(UInt32(16)); integer(UInt16(1)); integer(UInt16(1)); integer(UInt32(44100))
        integer(UInt32(88200)); integer(UInt16(2)); integer(UInt16(16))
        text("data"); integer(UInt32(samples * 2))
        for index in 0..<samples {
            let time = Double(index) / 44100
            integer(Int16(sin(time * 2 * .pi * 1100) * exp(-time * 180) * 22000))
        }
        return data
    }
}

private enum HistoryRange: String, CaseIterable {
    case day = "Day", week = "Week", month = "Month", year = "Year"
    var component: Calendar.Component {
        switch self { case .day: return .hour; case .year: return .month; default: return .day }
    }
    var buckets: Int {
        switch self { case .day: return 24; case .week: return 7; case .month: return 30; case .year: return 12 }
    }
}

private struct HistoryBucket: Identifiable {
    var date: Date
    var minutes: Double
    var id: Date { date }
}

struct FocusHistoryChart: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    @State private var range = HistoryRange.week
    private var buckets: [HistoryBucket] {
        let calendar = Calendar.current
        let end = calendar.dateInterval(of: range.component, for: store.now)?.start ?? store.now
        return (0..<range.buckets).reversed().compactMap { offset in
            guard let start = calendar.date(byAdding: range.component, value: -offset, to: end),
                  let next = calendar.date(byAdding: range.component, value: 1, to: start) else { return nil }
            let minutes = store.state.focus.history.filter { $0.endedAt >= start && $0.endedAt < next }.reduce(0) { $0 + $1.duration / 60 }
            return HistoryBucket(date: start, minutes: minutes)
        }
    }
    var body: some View {
        DynoCard("Your focus, over time") {
            HStack {
                Text("\(Int(buckets.reduce(0) { $0 + $1.minutes })) minutes").fontWeight(.medium)
                Spacer()
                DynoSegments(title: "History period", choices: HistoryRange.allCases.map { ($0.rawValue, $0) }, selection: $range).frame(width: 240)
            }
            Chart(buckets) { bucket in
                BarMark(x: .value("Date", bucket.date, unit: range.component), y: .value("Minutes", bucket.minutes))
                    .foregroundStyle(accent.color.gradient).cornerRadius(3)
            }
            .chartYScale(domain: 0...max(30, (buckets.map(\.minutes).max() ?? 0) * 1.15))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
            .frame(height: 100)
            .accessibilityLabel("Completed focus minutes for the last \(range.buckets) \(range.component == .hour ? "hours" : range.component == .month ? "months" : "days")")
        }
    }
}

final class BreakPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

@MainActor final class BreakScreenController {
    private var windows: [NSWindow] = []
    func show(store: DynoStore) {
        dismiss()
        for screen in NSScreen.screens {
            let window = BreakPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.appearance = store.state.preferences.appearance.nsAppearance
            window.contentView = NSHostingView(rootView: DynoThemedRoot(glassy: { _ in false }) { BreakScreenView(dismiss: { [weak self] in self?.dismiss() }) }.environmentObject(store))
            window.makeKeyAndOrderFront(nil)
            windows.append(window)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
    func dismiss() { windows.forEach { $0.close() }; windows.removeAll() }
}

private struct BreakScreenView: View {
    @EnvironmentObject private var store: DynoStore
    var dismiss: () -> Void
    var body: some View {
        ZStack {
            DynoPalette.canvas
            RadialGradient(colors: [DynoPalette.ink.opacity(0.13), .clear], center: .center, startRadius: 0, endRadius: 420)
            VStack(spacing: 25) {
                Image(systemName: "leaf").font(.system(size: 45, weight: .ultraLight)).foregroundStyle(DynoPalette.ink)
                Text("A little pause. A fresh perspective.").font(.system(size: 35, weight: .light, design: .rounded))
                Text("Look away from the screen. Stretch. Take a breath.").foregroundStyle(DynoPalette.secondary)
                Text(clockText(store.state.focus.clock.remaining(at: store.now))).font(.system(size: 85, weight: .ultraLight, design: .rounded)).monospacedDigit()
                HStack(spacing: 20) {
                    Button(store.state.focus.clock.isRunning ? "Pause break" : "Start break") { store.focusAction("toggle") }.buttonStyle(DynoPrimaryButtonStyle())
                    Button("Skip break") { store.focusAction("skip"); dismiss() }.buttonStyle(DynoButtonStyle())
                    Button("Back to island", action: dismiss).buttonStyle(DynoButtonStyle())
                }.controlSize(.large)
                Text("Escape closes this screen. You’re always in control.").font(.system(size: 13)).foregroundStyle(DynoPalette.secondary)
            }.padding(40)
        }
        .onChange(of: store.state.focus.phase) { _, phase in if phase == .work { dismiss() } }
    }
}
