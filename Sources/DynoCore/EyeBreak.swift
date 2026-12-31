import Foundation

/// Optional sound played while a focus work session is running.
public enum FocusSound: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, rain, brownNoise, pinkNoise, metronome

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: return "Off"
        case .rain: return "Rain"
        case .brownNoise: return "Brown"
        case .pinkNoise: return "Pink"
        case .metronome: return "Metronome"
        }
    }
    public var symbol: String {
        switch self {
        case .off: return "speaker.slash"
        case .rain: return "cloud.rain"
        case .brownNoise: return "waveform.path"
        case .pinkNoise: return "waveform"
        case .metronome: return "metronome"
        }
    }
}

/// Settings for smart 20-20-20 eye-strain and posture breaks.
public struct EyeBreakConfiguration: Codable, Equatable, Sendable {
    public var enabled = false
    public var intervalMinutes = 20
    public var breakSeconds = 20
    public var postureReminders = true
    public var smartPauseOnCalls = true
    public var smartPauseInFullscreen = true
    public var idleResetSeconds = 120

    public init(
        enabled: Bool = false,
        intervalMinutes: Int = 20,
        breakSeconds: Int = 20,
        postureReminders: Bool = true,
        smartPauseOnCalls: Bool = true,
        smartPauseInFullscreen: Bool = true,
        idleResetSeconds: Int = 120
    ) {
        self.enabled = enabled
        self.intervalMinutes = min(120, max(5, intervalMinutes))
        self.breakSeconds = min(300, max(10, breakSeconds))
        self.postureReminders = postureReminders
        self.smartPauseOnCalls = smartPauseOnCalls
        self.smartPauseInFullscreen = smartPauseInFullscreen
        self.idleResetSeconds = min(600, max(30, idleResetSeconds))
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? values.decodeIfPresent(Bool.self, forKey: .enabled)) ?? enabled
        intervalMinutes = min(120, max(5, (try? values.decodeIfPresent(Int.self, forKey: .intervalMinutes)) ?? intervalMinutes))
        breakSeconds = min(300, max(10, (try? values.decodeIfPresent(Int.self, forKey: .breakSeconds)) ?? breakSeconds))
        postureReminders = (try? values.decodeIfPresent(Bool.self, forKey: .postureReminders)) ?? postureReminders
        smartPauseOnCalls = (try? values.decodeIfPresent(Bool.self, forKey: .smartPauseOnCalls)) ?? smartPauseOnCalls
        smartPauseInFullscreen = (try? values.decodeIfPresent(Bool.self, forKey: .smartPauseInFullscreen)) ?? smartPauseInFullscreen
        idleResetSeconds = min(600, max(30, (try? values.decodeIfPresent(Int.self, forKey: .idleResetSeconds)) ?? idleResetSeconds))
    }
}

/// Tracks continuous screen time and triggers gentle 20-20-20 eye & posture breaks.
public struct EyeBreakEngine: Equatable, Sendable {
    public enum PauseReason: String, Equatable, Sendable {
        case call, fullscreen, idle, manual

        public var label: String {
            switch self {
            case .call: return "Paused · on a call"
            case .fullscreen: return "Paused · fullscreen"
            case .idle: return "Paused · away"
            case .manual: return "Paused"
            }
        }
    }

    public enum State: Equatable, Sendable {
        case disabled
        case counting(remaining: TimeInterval)
        case warning(remaining: TimeInterval)
        case onBreak(remaining: TimeInterval)
        case paused(reason: PauseReason, remaining: TimeInterval)
    }

    public enum Event: Equatable, Sendable {
        case breakStarted
        case breakEnded
    }

    public static let warningLeadSeconds: TimeInterval = 10

    public private(set) var state: State = .disabled
    public private(set) var completedToday = 0
    public private(set) var skippedToday = 0
    public private(set) var manuallyPaused = false

    private var remainingWork: TimeInterval = 20 * 60
    private var breakEnd: Date?
    private var lastTick: Date?
    private var countedDay: Date?

    public init() {}

    public var isWarning: Bool {
        if case .warning = state { return true }
        return false
    }

    public var isOnBreak: Bool {
        if case .onBreak = state { return true }
        return false
    }

    public var remainingSeconds: TimeInterval {
        switch state {
        case .disabled: return 0
        case .counting(let r), .warning(let r), .onBreak(let r), .paused(_, let r): return max(0, r)
        }
    }

    /// Advances the eye-break timer using real elapsed time, pausing automatically for calls, fullscreen, or idle time.
    @discardableResult
    public mutating func tick(
        at now: Date,
        config: EyeBreakConfiguration,
        idleSeconds: TimeInterval,
        inFullscreen: Bool,
        callActive: Bool,
        calendar: Calendar = .current
    ) -> Event? {
        rollDayIfNeeded(at: now, calendar: calendar)

        guard config.enabled else {
            state = .disabled
            breakEnd = nil
            lastTick = nil
            manuallyPaused = false
            remainingWork = TimeInterval(config.intervalMinutes * 60)
            return nil
        }

        let workDuration = TimeInterval(config.intervalMinutes * 60)
        if lastTick == nil {
            remainingWork = min(remainingWork, workDuration)
            if remainingWork <= 0 { remainingWork = workDuration }
            lastTick = now
        }

        if let end = breakEnd {
            let left = end.timeIntervalSince(now)
            if left <= 0 {
                breakEnd = nil
                completedToday += 1
                remainingWork = workDuration
                lastTick = now
                state = .counting(remaining: remainingWork)
                return .breakEnded
            }
            state = .onBreak(remaining: left)
            lastTick = now
            return nil
        }

        let delta = max(0, min(60, now.timeIntervalSince(lastTick ?? now)))
        lastTick = now

        // Returning from a natural break away from the Mac resets the work timer cleanly.
        if idleSeconds >= TimeInterval(config.idleResetSeconds) {
            remainingWork = workDuration
            state = .paused(reason: .idle, remaining: remainingWork)
            return nil
        }
        if manuallyPaused {
            state = .paused(reason: .manual, remaining: remainingWork)
            return nil
        }
        if config.smartPauseOnCalls && callActive {
            state = .paused(reason: .call, remaining: remainingWork)
            return nil
        }
        if config.smartPauseInFullscreen && inFullscreen {
            state = .paused(reason: .fullscreen, remaining: remainingWork)
            return nil
        }

        remainingWork = max(0, min(remainingWork, workDuration) - delta)
        if remainingWork <= 0 {
            let duration = TimeInterval(config.breakSeconds)
            breakEnd = now.addingTimeInterval(duration)
            state = .onBreak(remaining: duration)
            return .breakStarted
        }
        if remainingWork <= Self.warningLeadSeconds {
            state = .warning(remaining: remainingWork)
        } else {
            state = .counting(remaining: remainingWork)
        }
        return nil
    }

    /// Delays the upcoming or active break by the given number of minutes.
    public mutating func snooze(minutes: Int = 5, at now: Date, config: EyeBreakConfiguration) {
        guard config.enabled else { return }
        let seconds = TimeInterval(max(1, min(60, minutes)) * 60)
        breakEnd = nil
        manuallyPaused = false
        remainingWork = seconds
        lastTick = now
        state = remainingWork <= Self.warningLeadSeconds ? .warning(remaining: remainingWork) : .counting(remaining: remainingWork)
    }

    /// Skips the current break (or restarts the interval) and counts it as skipped if a break was active or imminent.
    public mutating func skip(at now: Date, config: EyeBreakConfiguration, calendar: Calendar = .current) {
        rollDayIfNeeded(at: now, calendar: calendar)
        if breakEnd != nil || isWarning { skippedToday += 1 }
        breakEnd = nil
        manuallyPaused = false
        remainingWork = TimeInterval(config.intervalMinutes * 60)
        lastTick = now
        state = config.enabled ? .counting(remaining: remainingWork) : .disabled
    }

    /// Immediately starts an eye break right now.
    public mutating func startBreakNow(at now: Date, config: EyeBreakConfiguration) {
        let duration = TimeInterval(config.breakSeconds)
        manuallyPaused = false
        breakEnd = now.addingTimeInterval(duration)
        lastTick = now
        state = .onBreak(remaining: duration)
    }

    /// Toggles a manual pause on the work countdown.
    public mutating func togglePause(at now: Date, config: EyeBreakConfiguration) {
        guard config.enabled, breakEnd == nil else { return }
        manuallyPaused.toggle()
        lastTick = now
        if manuallyPaused {
            state = .paused(reason: .manual, remaining: remainingWork)
        } else {
            state = remainingWork <= Self.warningLeadSeconds ? .warning(remaining: remainingWork) : .counting(remaining: remainingWork)
        }
    }

    /// Resets the countdown to a fresh interval.
    public mutating func reset(at now: Date, config: EyeBreakConfiguration) {
        breakEnd = nil
        manuallyPaused = false
        remainingWork = TimeInterval(config.intervalMinutes * 60)
        lastTick = now
        state = config.enabled ? .counting(remaining: remainingWork) : .disabled
    }

    private mutating func rollDayIfNeeded(at now: Date, calendar: Calendar) {
        let day = calendar.startOfDay(for: now)
        if countedDay != day {
            countedDay = day
            completedToday = 0
            skippedToday = 0
        }
    }
}
