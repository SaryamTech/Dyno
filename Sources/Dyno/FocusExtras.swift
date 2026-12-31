import AppKit
import AVFoundation
import Charts
import DynoCore
import SwiftUI

/// Synthesizes zero-dependency focus soundscapes (Rain, Brown noise, Pink noise) and a gentle metronome locally.
@MainActor final class FocusSoundEngine {
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var metronomeTimer: Timer?
    private var metronomePlayer: AVAudioPlayer?
    private var activeSound: FocusSound = .off
    private var activeVolume: Double = 0.35
    private var activeBPM = 0

    func configure(sound: FocusSound, enabled: Bool, volume: Double, bpm: Int) {
        let clampedVolume = min(1.0, max(0.05, volume))
        let clampedBPM = min(120, max(40, bpm))
        let effectiveSound: FocusSound = enabled ? sound : .off

        if effectiveSound == activeSound, abs(clampedVolume - activeVolume) < 0.01, (effectiveSound != .metronome || activeBPM == clampedBPM) {
            return
        }

        if effectiveSound == activeSound, effectiveSound != .off, effectiveSound != .metronome, let engine {
            engine.mainMixerNode.outputVolume = Float(clampedVolume * 0.45)
            activeVolume = clampedVolume
            return
        }

        stop()
        activeSound = effectiveSound
        activeVolume = clampedVolume
        activeBPM = clampedBPM

        switch effectiveSound {
        case .off:
            break
        case .metronome:
            startMetronome(bpm: clampedBPM, volume: clampedVolume)
        case .rain, .brownNoise, .pinkNoise:
            startAmbient(kind: effectiveSound, volume: clampedVolume)
        }
    }

    func stop() {
        metronomeTimer?.invalidate()
        metronomeTimer = nil
        metronomePlayer?.stop()
        if let engine {
            engine.stop()
            if let sourceNode { engine.detach(sourceNode) }
        }
        engine = nil
        sourceNode = nil
        activeSound = .off
        activeBPM = 0
    }

    private func startMetronome(bpm: Int, volume: Double) {
        if metronomePlayer == nil {
            metronomePlayer = try? AVAudioPlayer(data: Self.clickData())
            metronomePlayer?.prepareToPlay()
        }
        metronomePlayer?.volume = Float(min(0.4, volume * 0.35))
        let timer = Timer(timeInterval: 60 / Double(bpm), repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.metronomePlayer?.currentTime = 0
                self?.metronomePlayer?.play()
            }
        }
        metronomeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func startAmbient(kind: FocusSound, volume: Double) {
        let audioEngine = AVAudioEngine()
        let format = audioEngine.outputNode.outputFormat(forBus: 0)
        let sampleRate = format.sampleRate > 0 ? format.sampleRate : 44_100
        let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) ?? format

        final class NoiseState: @unchecked Sendable {
            var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
            var brownL: Float = 0
            var brownR: Float = 0
            var b0L: Float = 0; var b1L: Float = 0; var b2L: Float = 0
            var b0R: Float = 0; var b1R: Float = 0; var b2R: Float = 0
            var dropEnvL: Float = 0; var dropEnvR: Float = 0
            var dropPhaseL: Float = 0; var dropPhaseR: Float = 0

            func nextWhite() -> Float {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let bits = UInt32(truncatingIfNeeded: seed >> 33)
                return (Float(bits) / Float(UInt32.max >> 1)) - 1.0
            }
        }

        let state = NoiseState()
        let node = AVAudioSourceNode(format: renderFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let wL = state.nextWhite()
                let wR = state.nextWhite()
                let sampleL: Float
                let sampleR: Float

                switch kind {
                case .brownNoise:
                    state.brownL = max(-1, min(1, (state.brownL + 0.022 * wL) / 1.022))
                    state.brownR = max(-1, min(1, (state.brownR + 0.022 * wR) / 1.022))
                    sampleL = state.brownL * 2.2
                    sampleR = state.brownR * 2.2
                case .pinkNoise:
                    state.b0L = 0.99765 * state.b0L + wL * 0.0990460
                    state.b1L = 0.96300 * state.b1L + wL * 0.2965164
                    state.b2L = 0.57000 * state.b2L + wL * 1.0526913
                    state.b0R = 0.99765 * state.b0R + wR * 0.0990460
                    state.b1R = 0.96300 * state.b1R + wR * 0.2965164
                    state.b2R = 0.57000 * state.b2R + wR * 1.0526913
                    sampleL = (state.b0L + state.b1L + state.b2L + wL * 0.1848) * 0.16
                    sampleR = (state.b0R + state.b1R + state.b2R + wR * 0.1848) * 0.16
                case .rain:
                    // Soft stereo rain bed (filtered pink/brown blend) + subtle stochastic raindrop shimmer.
                    state.b0L = 0.992 * state.b0L + wL * 0.12
                    state.b1L = 0.850 * state.b1L + wL * 0.28
                    state.b0R = 0.992 * state.b0R + wR * 0.12
                    state.b1R = 0.850 * state.b1R + wR * 0.28
                    if wL > 0.9982 { state.dropEnvL = 0.18; state.dropPhaseL = 0 }
                    if wR > 0.9982 { state.dropEnvR = 0.18; state.dropPhaseR = 0 }
                    state.dropEnvL *= 0.994
                    state.dropEnvR *= 0.994
                    state.dropPhaseL += 0.28
                    state.dropPhaseR += 0.31
                    let dropL = sin(state.dropPhaseL) * state.dropEnvL
                    let dropR = sin(state.dropPhaseR) * state.dropEnvR
                    sampleL = (state.b0L * 0.45 + state.b1L * 0.18 + dropL) * 0.65
                    sampleR = (state.b0R * 0.45 + state.b1R * 0.18 + dropR) * 0.65
                case .off, .metronome:
                    sampleL = 0
                    sampleR = 0
                }

                if abl.count >= 2 {
                    abl[0].mData?.assumingMemoryBound(to: Float.self)[frame] = sampleL
                    abl[1].mData?.assumingMemoryBound(to: Float.self)[frame] = sampleR
                } else if let first = abl.first {
                    first.mData?.assumingMemoryBound(to: Float.self)[frame] = (sampleL + sampleR) * 0.5
                }
            }
            return noErr
        }

        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: renderFormat)
        audioEngine.mainMixerNode.outputVolume = Float(volume * 0.45)
        do {
            try audioEngine.start()
            engine = audioEngine
            sourceNode = node
        } catch {
            audioEngine.stop()
        }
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

enum BreakScreenKind {
    case focus
    case eyeBreak
}

@MainActor final class BreakScreenController {
    private var windows: [NSWindow] = []
    func show(store: DynoStore, kind: BreakScreenKind = .focus) {
        dismiss()
        for screen in NSScreen.screens {
            let window = BreakPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.appearance = store.state.preferences.appearance.nsAppearance
            window.contentView = NSHostingView(rootView: DynoThemedRoot(glassy: { _ in false }) {
                BreakScreenView(kind: kind, dismiss: { [weak self] in self?.dismiss() })
            }.environmentObject(store))
            window.makeKeyAndOrderFront(nil)
            windows.append(window)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
    func dismiss() { windows.forEach { $0.close() }; windows.removeAll() }
}

private struct BreakScreenView: View {
    @EnvironmentObject private var store: DynoStore
    let kind: BreakScreenKind
    var dismiss: () -> Void

    private static let postureTips = [
        "Look 20 feet away. Blink slowly and drop your shoulders.",
        "Unclench your jaw, lengthen your spine, and rest your gaze far away.",
        "Let your eyes soften on a distant point. Roll your shoulders back."
    ]

    var body: some View {
        ZStack {
            DynoPalette.canvas
            RadialGradient(colors: [DynoPalette.ink.opacity(0.13), .clear], center: .center, startRadius: 0, endRadius: 420)
            VStack(spacing: 25) {
                Image(systemName: kind == .eyeBreak ? "eye" : "leaf")
                    .font(.system(size: 45, weight: .ultraLight)).foregroundStyle(DynoPalette.ink)
                Text(kind == .eyeBreak ? "Rest your eyes." : "A little pause. A fresh perspective.")
                    .font(.system(size: 35, weight: .light, design: .rounded))
                Text(subtitle).foregroundStyle(DynoPalette.secondary)
                Text(clockText(remaining))
                    .font(.system(size: 85, weight: .ultraLight, design: .rounded)).monospacedDigit()
                HStack(spacing: 16) {
                    if kind == .eyeBreak {
                        Button("Snooze 2m") { store.snoozeEyeBreak(minutes: 2); dismiss() }.buttonStyle(DynoButtonStyle())
                        Button("Skip break") { store.skipEyeBreak(); dismiss() }.buttonStyle(DynoPrimaryButtonStyle())
                    } else {
                        Button(store.state.focus.clock.isRunning ? "Pause break" : "Start break") { store.focusAction("toggle") }.buttonStyle(DynoPrimaryButtonStyle())
                        Button("Skip break") { store.focusAction("skip"); dismiss() }.buttonStyle(DynoButtonStyle())
                        Button("Back to island", action: dismiss).buttonStyle(DynoButtonStyle())
                    }
                }.controlSize(.large)
                Text("Escape closes this screen. You’re always in control.").font(.system(size: 13)).foregroundStyle(DynoPalette.secondary)
            }.padding(40)
        }
        .onChange(of: store.state.focus.phase) { _, phase in if kind == .focus && phase == .work { dismiss() } }
        .onChange(of: store.eyeBreak.isOnBreak) { _, onBreak in if kind == .eyeBreak && !onBreak { dismiss() } }
    }

    private var remaining: TimeInterval {
        kind == .eyeBreak ? store.eyeBreak.remainingSeconds : store.state.focus.clock.remaining(at: store.now)
    }

    private var subtitle: String {
        if kind == .eyeBreak {
            if store.state.preferences.eyeBreak.postureReminders {
                let index = store.eyeBreak.completedToday % Self.postureTips.count
                return Self.postureTips[index]
            }
            return "Look 20 feet away from the screen for a few seconds."
        }
        return "Look away from the screen. Stretch. Take a breath."
    }
}
