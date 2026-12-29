import Foundation

public struct Countdown: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var duration: TimeInterval
    public private(set) var deadline: Date?
    public private(set) var pausedRemaining: TimeInterval
    public private(set) var completed: Bool

    public init(name: String, duration: TimeInterval, id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.duration = max(1, duration)
        self.pausedRemaining = max(1, duration)
        self.completed = false
    }

    public var isRunning: Bool { deadline != nil }
    public func remaining(at now: Date) -> TimeInterval {
        max(0, deadline.map { $0.timeIntervalSince(now) } ?? pausedRemaining)
    }
    public func progress(at now: Date) -> Double {
        min(1, max(0, 1 - remaining(at: now) / duration))
    }
    public mutating func start(at now: Date) {
        guard deadline == nil, !completed else { return }
        deadline = now.addingTimeInterval(pausedRemaining)
    }
    public mutating func pause(at now: Date) {
        guard deadline != nil else { return }
        pausedRemaining = remaining(at: now)
        deadline = nil
    }
    public mutating func restart(at now: Date, running: Bool = true) {
        pausedRemaining = duration
        completed = false
        deadline = running ? now.addingTimeInterval(duration) : nil
    }
    @discardableResult public mutating func tick(at now: Date) -> Bool {
        guard let deadline, deadline <= now, !completed else { return false }
        self.deadline = nil
        pausedRemaining = 0
        completed = true
        return true
    }
}

public struct FocusConfiguration: Codable, Equatable, Sendable {
    public var workMinutes: Int = 25
    public var shortBreakMinutes: Int = 5
    public var longBreakMinutes: Int = 15
    public var sessionsBeforeLongBreak: Int = 4
    public var autoStartWork = false
    public var autoStartBreaks = false
    public init() {}

    public func duration(for phase: FocusPhase) -> TimeInterval {
        let minutes: Int
        switch phase {
        case .work: minutes = workMinutes
        case .shortBreak: minutes = shortBreakMinutes
        case .longBreak: minutes = longBreakMinutes
        }
        return TimeInterval(min(180, max(1, minutes)) * 60)
    }
}

public enum FocusPhase: String, Codable, Sendable, CaseIterable {
    case work, shortBreak, longBreak
    public var title: String {
        switch self {
        case .work: return "Focus"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }
}

public struct FocusSession: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var endedAt: Date
    public var duration: TimeInterval
    public var task: String
    public init(endedAt: Date, duration: TimeInterval, task: String) {
        self.endedAt = endedAt
        self.duration = duration
        self.task = task
    }
}

public struct FocusEngine: Codable, Equatable, Sendable {
    public var configuration: FocusConfiguration
    public private(set) var phase: FocusPhase = .work
    public private(set) var completedInCycle = 0
    public private(set) var clock: Countdown
    public private(set) var history: [FocusSession] = []
    public var task = ""

    public init(configuration: FocusConfiguration = .init()) {
        self.configuration = configuration
        self.clock = Countdown(name: FocusPhase.work.title, duration: configuration.duration(for: .work))
    }
    public mutating func toggle(at now: Date) {
        if clock.isRunning { clock.pause(at: now) } else { clock.start(at: now) }
    }
    public mutating func restart(at now: Date) {
        clock = Countdown(name: phase.title, duration: configuration.duration(for: phase))
        clock.start(at: now)
    }
    public mutating func resetCycle() {
        phase = .work
        completedInCycle = 0
        clock = Countdown(name: phase.title, duration: configuration.duration(for: phase))
    }
    public mutating func clearHistory() { history.removeAll() }
    public mutating func skip(at now: Date) {
        advance(at: now, countWork: false, startAutomatically: false)
    }
    @discardableResult public mutating func tick(at now: Date) -> FocusPhase? {
        let endedAt = clock.deadline ?? now
        guard clock.tick(at: now) else { return nil }
        let finishedPhase = phase
        if phase == .work {
            history.append(FocusSession(endedAt: endedAt, duration: clock.duration, task: task))
            history = Array(history.suffix(10_000))
        }
        advance(at: now, countWork: true, startAutomatically: true)
        return finishedPhase
    }
    private mutating func advance(at now: Date, countWork: Bool, startAutomatically: Bool) {
        switch phase {
        case .work:
            if countWork { completedInCycle += 1 }
            phase = completedInCycle >= max(1, configuration.sessionsBeforeLongBreak) ? .longBreak : .shortBreak
        case .shortBreak: phase = .work
        case .longBreak:
            completedInCycle = 0
            phase = .work
        }
        clock = Countdown(name: phase.title, duration: configuration.duration(for: phase))
        let autoStart = phase == .work ? configuration.autoStartWork : configuration.autoStartBreaks
        if startAutomatically && autoStart { clock.start(at: now) }
    }
}

public struct Stopwatch: Codable, Equatable, Sendable {
    public private(set) var startedAt: Date?
    public private(set) var accumulated: TimeInterval = 0
    public private(set) var laps: [TimeInterval] = []
    public init() {}
    public var isRunning: Bool { startedAt != nil }
    public func elapsed(at now: Date) -> TimeInterval {
        max(0, accumulated + (startedAt.map { now.timeIntervalSince($0) } ?? 0))
    }
    public mutating func toggle(at now: Date) {
        if startedAt != nil {
            accumulated = elapsed(at: now)
            startedAt = nil
        } else { startedAt = now }
    }
    public mutating func lap(at now: Date) {
        guard isRunning else { return }
        laps.append(elapsed(at: now))
    }
    public mutating func reset() { self = Stopwatch() }
}

public func clockText(_ seconds: TimeInterval) -> String {
    let seconds = Int(ceil(min(TimeInterval(Int32.max), max(0, seconds.isFinite ? seconds : 0))))
    if seconds >= 3600 {
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
    return String(format: "%02d:%02d", seconds / 60, seconds % 60)
}
