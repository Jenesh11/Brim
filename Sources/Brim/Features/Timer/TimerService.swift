import BrimCore
import Foundation
import Observation

/// Drives `TimerEngine` with a single timer scheduled for the exact finish time (no
/// per-second ticking). Views show the time with their own `TimelineView`.
@MainActor
@Observable
final class TimerService {
    private(set) var engine = TimerEngine()
    /// The last countdown length, offered again as a one-tap restart.
    private(set) var lastCountdown: TimeInterval = 5 * 60

    @ObservationIgnored var onEvent: ((TimerEvent, TimerEngine) -> Void)?
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var fireTimer: Timer?

    init(settings: AppSettings) {
        self.settings = settings
    }

    var isActive: Bool { engine.isActive }
    var isRunning: Bool { engine.isRunning }
    var mode: TimerMode { engine.mode }

    func startCountdown(seconds: TimeInterval) {
        lastCountdown = seconds
        engine.startCountdown(seconds, at: Date())
        reschedule()
    }

    func startStopwatch() {
        engine.startStopwatch(at: Date())
        reschedule()
    }

    func startPomodoro() {
        engine.pomodoro = PomodoroConfig(
            focus: TimeInterval(max(1, settings.pomodoroFocusMinutes) * 60),
            shortBreak: TimeInterval(max(1, settings.pomodoroShortBreakMinutes) * 60),
            longBreak: TimeInterval(max(1, settings.pomodoroLongBreakMinutes) * 60),
            sessionsBeforeLongBreak: max(1, settings.pomodoroSessions),
            autoStartNextPhase: settings.pomodoroAutoStart
        )
        engine.startPomodoro(at: Date())
        reschedule()
    }

    func togglePause() {
        engine.togglePause(at: Date())
        reschedule()
    }

    func addMinute() {
        engine.add(60, at: Date())
        reschedule()
    }

    func skip() {
        if let event = engine.skip(at: Date()) { onEvent?(event, engine) }
        reschedule()
    }

    func stop() {
        engine.stop()
        reschedule()
    }

    /// Clears a finished countdown off the notch.
    func dismissFinished() {
        if engine.status == .finished { engine.stop() }
    }

    private func reschedule() {
        fireTimer?.invalidate()
        fireTimer = nil
        guard let fireDate = engine.fireDate(from: Date()) else { return }
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fire() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        fireTimer = timer
    }

    private func fire() {
        if let event = engine.tick(at: Date()) {
            onEvent?(event, engine)
        }
        reschedule()
    }
}
