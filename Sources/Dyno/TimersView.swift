import DynoCore
import SwiftUI

struct TimersView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    @State private var name = ""
    @State private var minutes: Double = 5
    @State private var stopwatchMode = false
    @FocusState private var minutesFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DynoSegments(title: "Timer mode", choices: [("Timers", false), ("Stopwatch", true)], selection: $stopwatchMode)
            if stopwatchMode { stopwatch } else { timers }
        }
    }
    private var timers: some View {
        VStack(spacing: 12) {
            DynoCard("New timer") {
                HStack {
                    DynoTextField("Name your timer", text: $name)
                    TextField("Minutes", value: $minutes, format: .number).focused($minutesFocused).multilineTextAlignment(.trailing).modifier(FieldFrame(focused: minutesFocused)).frame(width: 58)
                    Text("min").foregroundStyle(DynoPalette.secondary)
                    Button("Start") {
                        store.addTimer(name: name, minutes: minutes)
                        name = ""
                    }.buttonStyle(DynoPrimaryButtonStyle()).disabled(!minutes.isFinite || minutes <= 0 || minutes > 1440)
                }
                HStack(spacing: 6) {
                    Text("Quick start, in minutes").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                    Spacer(minLength: 4)
                    ForEach([1, 5, 10, 15, 30, 60], id: \.self) { value in
                        Button("\(value)") { store.addTimer(name: name, minutes: Double(value)) }.accessibilityLabel("Start a timer of \(value) minutes")
                            .buttonStyle(DynoButtonStyle())
                    }
                }
            }
            if store.state.timers.isEmpty {
                EmptyFeature(symbol: "timer", title: "Nothing ticking. Yet.", detail: "Start as many named timers as you need. They’ll keep time while your Mac sleeps.")
            }
            ForEach(store.state.timers) { timer in
                DynoCard {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().stroke(DynoPalette.elevated, lineWidth: 3)
                            Circle().trim(from: 0, to: timer.progress(at: store.now))
                                .stroke(accent.color, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                            Image(systemName: timer.completed ? "checkmark" : "timer").foregroundStyle(DynoPalette.ink)
                        }.frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(timer.name).fontWeight(.medium)
                            Text(timer.completed ? "Complete" : timer.isRunning ? "Counting down" : "Paused").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                        }
                        Spacer()
                        Text(clockText(timer.remaining(at: store.now))).font(.system(size: 24, weight: .light, design: .rounded)).monospacedDigit()
                        IconButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", label: timer.isRunning ? "Pause timer" : "Start timer") { store.toggleTimer(timer.id) }
                        IconButton(symbol: "arrow.counterclockwise", label: "Restart timer") { store.restartTimer(timer.id) }
                        IconButton(symbol: "xmark", label: "Delete timer") { store.deleteTimer(timer.id) }
                    }
                }
            }
        }
    }
    private var stopwatch: some View {
        DynoCard {
            VStack(spacing: 22) {
                Text(clockText(store.state.stopwatch.elapsed(at: store.now)))
                    .font(.system(size: 60, weight: .ultraLight, design: .rounded)).monospacedDigit()
                    .frame(maxWidth: .infinity).padding(.top, 20)
                HStack(spacing: 20) {
                    IconButton(symbol: "arrow.counterclockwise", label: "Reset stopwatch") { store.state.stopwatch.reset(); store.changed() }
                    IconButton(symbol: store.state.stopwatch.isRunning ? "pause.fill" : "play.fill", label: store.state.stopwatch.isRunning ? "Pause stopwatch" : "Start stopwatch", prominent: true) {
                        store.state.stopwatch.toggle(at: Date()); store.changed()
                    }
                    IconButton(symbol: "flag.fill", label: "Record lap") { store.state.stopwatch.lap(at: Date()); store.changed() }
                        .disabled(!store.state.stopwatch.isRunning)
                }
                ForEach(Array(store.state.stopwatch.laps.enumerated()).reversed(), id: \.offset) { index, elapsed in
                    HStack {
                        Text("Lap \(index + 1)").foregroundStyle(DynoPalette.secondary)
                        Spacer()
                        Text(clockText(elapsed)).monospacedDigit()
                    }
                }
            }
        }
    }
}
