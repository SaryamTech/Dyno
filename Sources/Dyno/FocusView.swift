import DynoCore
import SwiftUI

/// Unified Focus, Smart Eye Breaks, Timers, and Stopwatch workspace on the Focus tab.
struct FocusWorkspaceView: View {
    @EnvironmentObject private var store: DynoStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DynoSegments(
                title: "Focus section",
                choices: FocusSubtab.allCases.map { ($0.title, $0) },
                selection: $store.focusSubtab
            )
            switch store.focusSubtab {
            case .focus: FocusView()
            case .breaks: EyeBreaksView()
            case .timers: TimersPanelView()
            case .stopwatch: StopwatchPanelView()
            }
        }
    }
}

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
                    VStack(alignment: .leading, spacing: 14) {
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
            soundCard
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
        .onDisappear { if store.previewingSound { store.previewingSound = false } }
        .confirmationDialog("Interrupt this focus session?", isPresented: Binding(get: { pendingInterruption != nil }, set: { if !$0 { pendingInterruption = nil } })) {
            Button("Yes, continue") {
                if let action = pendingInterruption { store.focusAction(action) }
                pendingInterruption = nil
            }
            Button("Keep focusing", role: .cancel) { pendingInterruption = nil }
        }
    }

    private var soundCard: some View {
        DynoCard("Focus soundscape") {
            DynoSegments(
                title: "Focus sound",
                choices: FocusSound.allCases.map { ($0.title, $0) },
                selection: $store.state.preferences.focusSound
            )
            .onChange(of: store.state.preferences.focusSound) { _, newValue in
                if newValue == .off { store.previewingSound = false }
                store.changed()
            }
            if store.state.preferences.focusSound != .off {
                HStack(spacing: 10) {
                    Image(systemName: store.state.preferences.focusSound.symbol).foregroundStyle(DynoPalette.secondary).frame(width: 18)
                    DynoSlider(
                        title: "Focus sound volume",
                        value: $store.state.preferences.focusSoundVolume,
                        range: 0.05...1.0,
                        step: 0.05,
                        spoken: "\(Int((store.state.preferences.focusSoundVolume * 100).rounded())) percent"
                    )
                    .onChange(of: store.state.preferences.focusSoundVolume) { _, _ in store.changed() }
                    Button(store.previewingSound ? "Stop" : "Preview") {
                        store.previewingSound.toggle()
                    }.buttonStyle(DynoButtonStyle()).fixedSize()
                }
                Text("Synthesized locally on your Mac while focusing — no audio files or network needed.")
                    .font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
            }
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

/// Smart 20-20-20 Eye-Strain & Posture Breaks view inside the Focus tab.
struct EyeBreaksView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore

    private var config: EyeBreakConfiguration { store.state.preferences.eyeBreak }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DynoCard {
                HStack(spacing: 18) {
                    ZStack {
                        Circle().stroke(DynoPalette.elevated, lineWidth: 5)
                        Circle().trim(from: 0, to: progress)
                            .stroke(accent.color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 3) {
                            Image(systemName: statusSymbol).font(.system(size: 16)).foregroundStyle(accent.color)
                            Text(config.enabled ? clockText(store.eyeBreak.remainingSeconds) : "OFF")
                                .font(.system(size: 20, weight: .light, design: .rounded)).monospacedDigit()
                        }
                    }.frame(width: 108, height: 108)
                    VStack(alignment: .leading, spacing: 10) {
                        SettingSwitch("Smart 20-20-20 eye breaks", isOn: $store.state.preferences.eyeBreak.enabled)
                            .onChange(of: store.state.preferences.eyeBreak.enabled) { _, enabled in
                                if enabled { store.eyeBreak.reset(at: Date(), config: store.state.preferences.eyeBreak) }
                                store.changed()
                            }
                        Text(statusDescription).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                        HStack(spacing: 8) {
                            Button("Take break now") { store.startEyeBreakNow() }.buttonStyle(DynoPrimaryButtonStyle())
                            if config.enabled {
                                Button("Snooze 5m") { store.snoozeEyeBreak(minutes: 5) }.buttonStyle(DynoButtonStyle())
                                Button(store.eyeBreak.manuallyPaused ? "Resume" : "Pause") { store.toggleEyeBreakPause() }.buttonStyle(DynoButtonStyle())
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(spacing: 12) {
                DynoCard {
                    Text("\(store.eyeBreak.completedToday)").font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                    DashboardLabel(title: "Breaks taken today")
                }
                DynoCard {
                    Text("\(store.eyeBreak.skippedToday)").font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                    DashboardLabel(title: "Skipped today")
                }
            }
            DynoCard("Schedule & smart pauses") {
                SettingRow("Remind every") {
                    DynoStepper(title: "Remind every", value: $store.state.preferences.eyeBreak.intervalMinutes, range: 5...120, step: 5, text: "\(config.intervalMinutes) min")
                }
                SettingRow("Break length") {
                    DynoStepper(title: "Break length", value: $store.state.preferences.eyeBreak.breakSeconds, range: 10...120, step: 10, text: "\(config.breakSeconds) sec")
                }
                SettingSwitch("Show posture & blink reminders", isOn: $store.state.preferences.eyeBreak.postureReminders)
                SettingSwitch("Pause automatically during calls", isOn: $store.state.preferences.eyeBreak.smartPauseOnCalls)
                SettingSwitch("Pause over fullscreen apps", isOn: $store.state.preferences.eyeBreak.smartPauseInFullscreen)
                SettingRow("Reset after away for") {
                    DynoStepper(title: "Reset after away", value: $store.state.preferences.eyeBreak.idleResetSeconds, range: 30...600, step: 30, text: "\(config.idleResetSeconds / 60)m \(config.idleResetSeconds % 60 == 0 ? "" : "\(config.idleResetSeconds % 60)s")".trimmingCharacters(in: .whitespaces))
                }
                Text("Call detection checks whether any app is using your Mac’s audio input without recording or asking for microphone permission. A 10-second preview appears in the idle notch before each break.")
                    .font(.system(size: 11.5)).foregroundStyle(DynoPalette.secondary)
            }
            .onChange(of: store.state.preferences.eyeBreak) { _, _ in store.changed() }
        }
    }

    private var progress: CGFloat {
        guard config.enabled else { return 0 }
        let total: TimeInterval = store.eyeBreak.isOnBreak ? TimeInterval(config.breakSeconds) : TimeInterval(config.intervalMinutes * 60)
        guard total > 0 else { return 0 }
        return CGFloat(min(1, max(0, 1 - store.eyeBreak.remainingSeconds / total)))
    }

    private var statusSymbol: String {
        switch store.eyeBreak.state {
        case .disabled: return "eye.slash"
        case .counting: return "eye"
        case .warning: return "eye.trianglebadge.exclamationmark"
        case .onBreak: return "sparkles"
        case .paused: return "pause.circle"
        }
    }

    private var statusDescription: String {
        switch store.eyeBreak.state {
        case .disabled: return "Look 20 feet away for 20 seconds every 20 minutes to reduce eye strain."
        case .counting: return "Counting continuous screen time."
        case .warning: return "Break starting in seconds — finish your thought."
        case .onBreak: return "Resting your eyes right now."
        case .paused(let reason, _): return reason.label
        }
    }
}
