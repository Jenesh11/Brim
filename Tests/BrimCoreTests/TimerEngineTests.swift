import BrimCore
import Foundation
import Testing

@Suite("Timer engine")
struct TimerEngineTests {
    let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func countdownTracksRemainingTimeAndFinishes() {
        var engine = TimerEngine()
        engine.startCountdown(60, at: start)

        #expect(engine.status == .running)
        #expect(engine.remaining(at: start.addingTimeInterval(15)) == 45)
        #expect(engine.progress(at: start.addingTimeInterval(30)) == 0.5)
        #expect(engine.tick(at: start.addingTimeInterval(59)) == nil)
        #expect(engine.tick(at: start.addingTimeInterval(60)) == .countdownFinished)
        #expect(engine.status == .finished)
        #expect(engine.remaining(at: start.addingTimeInterval(500)) == 0)
    }

    @Test func pausingFreezesTheClock() {
        var engine = TimerEngine()
        engine.startCountdown(100, at: start)
        engine.pause(at: start.addingTimeInterval(10))
        #expect(engine.remaining(at: start.addingTimeInterval(80)) == 90)
        #expect(engine.fireDate(from: start.addingTimeInterval(80)) == nil)

        engine.resume(at: start.addingTimeInterval(80))
        #expect(engine.remaining(at: start.addingTimeInterval(90)) == 80)
        #expect(engine.fireDate(from: start.addingTimeInterval(90)) == start.addingTimeInterval(170))
    }

    @Test func addingTimeExtendsAndRestartsFinishedCountdowns() {
        var engine = TimerEngine()
        engine.startCountdown(60, at: start)
        engine.add(60, at: start.addingTimeInterval(30))
        #expect(engine.remaining(at: start.addingTimeInterval(30)) == 90)

        _ = engine.tick(at: start.addingTimeInterval(120))
        #expect(engine.status == .finished)
        engine.add(60, at: start.addingTimeInterval(200))
        #expect(engine.status == .running)
        #expect(engine.remaining(at: start.addingTimeInterval(230)) == 30)
    }

    @Test func removingTimeNeverGoesBelowWhatHasElapsed() {
        var engine = TimerEngine()
        engine.startCountdown(60, at: start)
        engine.add(-600, at: start.addingTimeInterval(20))
        #expect(engine.remaining(at: start.addingTimeInterval(20)) == 1)
    }

    @Test func stopwatchCountsUpAndNeverFinishes() {
        var engine = TimerEngine()
        engine.startStopwatch(at: start)
        #expect(engine.displayTime(at: start.addingTimeInterval(3_725)) == 3_725)
        #expect(engine.tick(at: start.addingTimeInterval(10_000)) == nil)
        #expect(engine.fireDate(from: start) == nil)
    }

    @Test func pomodoroCyclesThroughBreaksAndALongBreak() {
        var engine = TimerEngine(pomodoro: PomodoroConfig(focus: 10, shortBreak: 2, longBreak: 5, sessionsBeforeLongBreak: 2))
        engine.startPomodoro(at: start)
        var now = start

        now += 10
        #expect(engine.tick(at: now) == .phaseFinished(completed: .focus, next: .shortBreak))
        now += 2
        #expect(engine.tick(at: now) == .phaseFinished(completed: .shortBreak, next: .focus))
        now += 10
        #expect(engine.tick(at: now) == .phaseFinished(completed: .focus, next: .longBreak))
        #expect(engine.completedFocusSessions == 2)
        #expect(engine.duration == 5)
        #expect(engine.status == .running)
    }

    @Test func pomodoroWaitsBetweenPhasesWhenAutoStartIsOff() {
        var engine = TimerEngine(pomodoro: PomodoroConfig(focus: 10, shortBreak: 2, autoStartNextPhase: false))
        engine.startPomodoro(at: start)
        _ = engine.tick(at: start + 10)
        #expect(engine.status == .paused)
        #expect(engine.phase == .shortBreak)
        #expect(engine.remaining(at: start + 100) == 2)
    }

    @Test func stopResetsEverything() {
        var engine = TimerEngine()
        engine.startPomodoro(at: start)
        engine.stop()
        #expect(engine.status == .idle)
        #expect(!engine.isActive)
        #expect(engine.duration == 0)
    }
}
