import Foundation

/// What the timer is measuring.
public enum TimerMode: String, Codable, CaseIterable, Sendable {
    case countdown
    case stopwatch
    case pomodoro
}

/// The current stretch of a Pomodoro cycle.
public enum PomodoroPhase: String, Codable, Sendable {
    case focus
    case shortBreak
    case longBreak

    public var isBreak: Bool { self != .focus }
}

public struct PomodoroConfig: Codable, Equatable, Sendable {
    public var focus: TimeInterval
    public var shortBreak: TimeInterval
    public var longBreak: TimeInterval
    public var sessionsBeforeLongBreak: Int
    public var autoStartNextPhase: Bool

    public init(
        focus: TimeInterval = 25 * 60,
        shortBreak: TimeInterval = 5 * 60,
        longBreak: TimeInterval = 15 * 60,
        sessionsBeforeLongBreak: Int = 4,
        autoStartNextPhase: Bool = true
    ) {
        self.focus = focus
        self.shortBreak = shortBreak
        self.longBreak = longBreak
        self.sessionsBeforeLongBreak = sessionsBeforeLongBreak
        self.autoStartNextPhase = autoStartNextPhase
    }

    public func duration(of phase: PomodoroPhase) -> TimeInterval {
        switch phase {
        case .focus: focus
        case .shortBreak: shortBreak
        case .longBreak: longBreak
        }
    }
}

public enum TimerEvent: Equatable, Sendable {
    /// A plain countdown reached zero.
    case countdownFinished
    /// A Pomodoro phase ended and the cycle moved on to `next`.
    case phaseFinished(completed: PomodoroPhase, next: PomodoroPhase)
}

/// A clock-driven timer state machine. It never schedules anything itself: callers pass
/// the current time in, which keeps it deterministic and trivially testable.
public struct TimerEngine: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case idle
        case running
        case paused
        case finished
    }

    public private(set) var mode: TimerMode = .countdown
    public private(set) var status: Status = .idle
    /// Target length of the current countdown or Pomodoro phase. Zero for the stopwatch.
    public private(set) var duration: TimeInterval = 0
    public private(set) var phase: PomodoroPhase = .focus
    public private(set) var completedFocusSessions = 0
    public var pomodoro: PomodoroConfig

    private var accumulated: TimeInterval = 0
    private var startedAt: Date?

    public init(pomodoro: PomodoroConfig = PomodoroConfig()) {
        self.pomodoro = pomodoro
    }

    // MARK: Reading

    public var isActive: Bool { status == .running || status == .paused }
    public var isRunning: Bool { status == .running }
    public var countsDown: Bool { mode != .stopwatch }

    public func elapsed(at now: Date) -> TimeInterval {
        let total = unclampedElapsed(at: now)
        return countsDown ? min(total, duration) : total
    }

    public func remaining(at now: Date) -> TimeInterval {
        guard countsDown else { return 0 }
        return max(0, duration - elapsed(at: now))
    }

    /// The value a clock face shows: time left when counting down, time elapsed otherwise.
    public func displayTime(at now: Date) -> TimeInterval {
        countsDown ? remaining(at: now) : elapsed(at: now)
    }

    /// Fraction of the countdown already used, from 0 to 1. Always 0 for the stopwatch.
    public func progress(at now: Date) -> Double {
        guard countsDown, duration > 0 else { return 0 }
        return min(1, max(0, elapsed(at: now) / duration))
    }

    /// The moment the running countdown reaches zero, or nil if nothing is counting down.
    public func fireDate(from now: Date) -> Date? {
        guard status == .running, countsDown else { return nil }
        return now.addingTimeInterval(remaining(at: now))
    }

    // MARK: Controlling

    public mutating func startCountdown(_ seconds: TimeInterval, at now: Date) {
        mode = .countdown
        phase = .focus
        completedFocusSessions = 0
        begin(duration: max(1, seconds), at: now)
    }

    public mutating func startStopwatch(at now: Date) {
        mode = .stopwatch
        phase = .focus
        completedFocusSessions = 0
        begin(duration: 0, at: now)
    }

    public mutating func startPomodoro(at now: Date) {
        mode = .pomodoro
        phase = .focus
        completedFocusSessions = 0
        begin(duration: pomodoro.duration(of: .focus), at: now)
    }

    public mutating func pause(at now: Date) {
        guard status == .running else { return }
        accumulated = unclampedElapsed(at: now)
        startedAt = nil
        status = .paused
    }

    public mutating func resume(at now: Date) {
        guard status == .paused else { return }
        startedAt = now
        status = .running
    }

    public mutating func togglePause(at now: Date) {
        if status == .running { pause(at: now) } else { resume(at: now) }
    }

    /// Ends whatever is running and returns to idle.
    public mutating func stop() {
        status = .idle
        accumulated = 0
        startedAt = nil
        duration = 0
        phase = .focus
        completedFocusSessions = 0
    }

    /// Adds (or with a negative value removes) time from the countdown. Extending a
    /// countdown that already finished starts it again with just the extra time.
    public mutating func add(_ seconds: TimeInterval, at now: Date) {
        guard countsDown else { return }
        switch status {
        case .finished:
            guard seconds > 0 else { return }
            accumulated = 0
            duration = seconds
            startedAt = now
            status = .running
        case .running, .paused:
            duration = max(elapsed(at: now) + 1, duration + seconds)
        case .idle:
            break
        }
    }

    /// Ends the current countdown or Pomodoro phase right away.
    public mutating func skip(at now: Date) -> TimerEvent? {
        guard isActive, countsDown else { return nil }
        return complete(at: now)
    }

    /// Call when a scheduled fire date arrives. Returns an event if something finished.
    public mutating func tick(at now: Date) -> TimerEvent? {
        guard status == .running, countsDown, remaining(at: now) <= 0 else { return nil }
        return complete(at: now)
    }

    // MARK: Private

    private mutating func complete(at now: Date) -> TimerEvent? {
        switch mode {
        case .stopwatch:
            return nil
        case .countdown:
            accumulated = duration
            startedAt = nil
            status = .finished
            return .countdownFinished
        case .pomodoro:
            let finished = phase
            let next: PomodoroPhase
            if finished == .focus {
                completedFocusSessions += 1
                let cycle = max(1, pomodoro.sessionsBeforeLongBreak)
                next = completedFocusSessions % cycle == 0 ? .longBreak : .shortBreak
            } else {
                next = .focus
            }
            phase = next
            accumulated = 0
            duration = pomodoro.duration(of: next)
            if pomodoro.autoStartNextPhase {
                startedAt = now
                status = .running
            } else {
                startedAt = nil
                status = .paused
            }
            return .phaseFinished(completed: finished, next: next)
        }
    }

    private mutating func begin(duration: TimeInterval, at now: Date) {
        self.duration = duration
        accumulated = 0
        startedAt = now
        status = .running
    }

    private func unclampedElapsed(at now: Date) -> TimeInterval {
        accumulated + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
}
