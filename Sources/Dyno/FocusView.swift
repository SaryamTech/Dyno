import DynoCore
import SwiftUI

struct FocusView: View {
    @Environment(\.dynoAccent) private var theme
    @EnvironmentObject private var store: DynoStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || store.state.preferences.reduceMotion }
    @State private var showConfiguration = false
    @State private var pendingInterruption: String?
    private var focus: FocusEngine { store.state.focus }
    private var accent: Color { theme.color }
    private var today: [FocusSession] { focus.history.filter { Calendar.current.isDateInToday($0.endedAt) } }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("\(focus.phase == .work ? "" : "\(focus.phase.title) · ")Session \(min(focus.completedInCycle + 1, focus.configuration.sessionsBeforeLongBreak)) of \(focus.configuration.sessionsBeforeLongBreak)")
                    .font(.system(size: 13)).foregroundStyle(DynoPalette.secondary)
                Spacer()
                IconButton(symbol: "slider.horizontal.3", label: "Focus settings") { showConfiguration.toggle() }
            }
            DynoCard {
                HStack(spacing: 26) {
                    ZStack {
                        Circle().stroke(DynoPalette.elevated, lineWidth: 6)
                        Circle().trim(from: 0, to: focus.clock.progress(at: store.now))
                            .stroke(accent, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                        VStack(spacing: 6) {
                            Text(clockText(focus.clock.remaining(at: store.now)))
                                .font(.system(size: 31, weight: .light, design: .rounded)).monospacedDigit()
                                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                            Text(focus.clock.isRunning ? focus.phase.title.uppercased() : focus.clock.progress(at: store.now) > 0 ? "PAUSED" : "READY")
                                .font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(DynoPalette.secondary)
                        }
                    }.frame(width: 154, height: 154).padding(6)
                    VStack(alignment: .leading, spacing: 16) {
                        DynoTextField("What are you working on?", text: $store.state.focus.task)
                            .onChange(of: store.state.focus.task) { _, _ in store.changed() }
                        HStack(spacing: 6) {
                            ForEach(0..<max(1, min(12, focus.configuration.sessionsBeforeLongBreak)), id: \.self) { index in
                                Capsule().fill(index < focus.completedInCycle ? accent : DynoPalette.elevated).frame(width: 18, height: 5)
                            }
                        }.accessibilityLabel("\(focus.completedInCycle) completed sessions in this cycle")
                        HStack(spacing: 12) {
                            IconButton(symbol: "arrow.counterclockwise", label: "Restart this phase") { perform("restart") }
                            IconButton(symbol: focus.clock.isRunning ? "pause.fill" : "play.fill", label: focus.clock.isRunning ? "Pause" : "Start", prominent: true) { perform("toggle") }
                            IconButton(symbol: "forward.end.fill", label: "Skip phase without recording a session") { perform("skip") }
                        }
                        Button("Reset cycle") { perform("reset") }.buttonStyle(DynoPlainButtonStyle()).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if showConfiguration { configuration }
            HStack(spacing: 12) {
                stat("\(today.count)", "Sessions today")
                stat("\(Int(today.reduce(0) { $0 + $1.duration } / 60))m", "Time well spent")
                stat("\(focus.history.count)", "All-time sessions")
            }
            FocusHistoryChart()
            if !focus.history.isEmpty {
                DynoCard("Recent sessions") {
                    ForEach(focus.history.suffix(5).reversed()) { session in
                        HStack {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
                            Text(session.task.isEmpty ? "Focused work" : session.task).lineLimit(1)
                            Spacer()
                            Text(session.endedAt, format: .dateTime.month(.abbreviated).day().hour().minute()).foregroundStyle(DynoPalette.secondary)
                            Text("\(Int(session.duration / 60))m").monospacedDigit()
                        }.font(.system(size: 13))
                    }
                    Button("Export session history…") { store.exportHistory() }.buttonStyle(DynoPlainButtonStyle()).foregroundStyle(accent)
                }
            }
            Text("Skipped phases don’t count as work. Timers continue through sleep. After a missed deadline, the next phase starts when Dyno resumes.")
                .font(.system(size: 12)).foregroundStyle(DynoPalette.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Interrupt this focus session?", isPresented: Binding(get: { pendingInterruption != nil }, set: { if !$0 { pendingInterruption = nil } })) {
            Button("Yes, continue") {
                if let action = pendingInterruption { store.focusAction(action) }
                pendingInterruption = nil
            }
            Button("Keep focusing", role: .cancel) { pendingInterruption = nil }
        }
    }
    private func perform(_ action: String) {
        if store.state.preferences.confirmFocusInterruptions && focus.phase == .work && focus.clock.isRunning { pendingInterruption = action }
        else { store.focusAction(action) }
    }
    private func stat(_ value: String, _ label: String) -> some View {
        DynoCard {
            Text(value).font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
            DashboardLabel(title: label)
        }
    }
    private var configuration: some View {
        DynoCard("Your rhythm") {
            step("Focus", "\(focus.configuration.workMinutes) min", $store.state.focus.configuration.workMinutes, 1...180)
            step("Short break", "\(focus.configuration.shortBreakMinutes) min", $store.state.focus.configuration.shortBreakMinutes, 1...60)
            step("Long break", "\(focus.configuration.longBreakMinutes) min", $store.state.focus.configuration.longBreakMinutes, 1...120)
            step("Long break after", "\(focus.configuration.sessionsBeforeLongBreak) sessions", $store.state.focus.configuration.sessionsBeforeLongBreak, 1...12)
            SettingSwitch("Automatically start breaks", isOn: $store.state.focus.configuration.autoStartBreaks)
            SettingSwitch("Automatically start focus", isOn: $store.state.focus.configuration.autoStartWork)
            Text("Duration changes apply to the next phase, or restart to apply now.").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
        }
        .onChange(of: store.state.focus.configuration) { _, _ in store.changed(reschedule: true) }
    }
    private func step(_ title: String, _ value: String, _ binding: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        SettingRow(title) {
            DynoStepper(title: title, value: binding, range: range, text: value)
        }
    }
}
