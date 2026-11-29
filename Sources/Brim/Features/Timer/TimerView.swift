import BrimCore
import SwiftUI

/// Countdown, stopwatch and Pomodoro, with a big animated ring.
struct TimerView: View {
    @Environment(TimerService.self) private var timer
    @Environment(AppSettings.self) private var settings
    @State private var mode: TimerMode = .countdown
    @State private var customMinutes = 20

    var body: some View {
        let engine = timer.engine
        HStack(spacing: 22) {
            TimerDial(engine: engine)
                .frame(width: 148, height: 148)

            VStack(alignment: .leading, spacing: 12) {
                ModePicker(selection: engine.isActive || engine.status == .finished ? engine.mode : mode) { newMode in
                    guard !engine.isActive else { return }
                    withAnimation(Motion.animation(.content, settings)) { mode = newMode }
                }
                .disabled(engine.isActive)
                .opacity(engine.isActive ? 0.55 : 1)

                ZStack(alignment: .topLeading) {
                    if engine.isActive || engine.status == .finished {
                        RunningControls(engine: engine)
                            .transition(.popover(from: .topLeading))
                    } else {
                        setup.transition(.popover(from: .topLeading))
                    }
                }
                .animation(Motion.animation(.content, settings), value: engine.status)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { if timer.isActive { mode = timer.mode } }
    }

    @ViewBuilder
    private var setup: some View {
        switch mode {
        case .countdown:
            VStack(alignment: .leading, spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(60), spacing: 6), count: 6), alignment: .leading, spacing: 6) {
                    ForEach(settings.timerPresets, id: \.self) { minutes in
                        PresetChip(title: minutes >= 60 ? "\(minutes / 60)h" : "\(minutes)m") {
                            timer.startCountdown(seconds: TimeInterval(minutes * 60))
                        }
                    }
                }
                HStack(spacing: 6) {
                    IconButton(symbol: "minus", size: 11, diameter: 24) { customMinutes = max(1, customMinutes - (customMinutes > 10 ? 5 : 1)) }
                    Text("\(customMinutes) min")
                        .font(.notch(13, weight: .semibold))
                        .monospacedDigit()
                        .frame(minWidth: 56)
                        .contentTransition(.numericText(value: Double(customMinutes)))
                        .animation(.snappy, value: customMinutes)
                    IconButton(symbol: "plus", size: 11, diameter: 24) { customMinutes = min(600, customMinutes + (customMinutes >= 10 ? 5 : 1)) }
                    PillButton(title: "Start", symbol: "play.fill", tint: Theme.orange) {
                        timer.startCountdown(seconds: TimeInterval(customMinutes * 60))
                    }
                }
            }
        case .stopwatch:
            VStack(alignment: .leading, spacing: 8) {
                Text("Count up from zero. Pause any time.")
                    .font(.notch(12))
                    .foregroundStyle(Theme.tertiary)
                PillButton(title: "Start Stopwatch", symbol: "play.fill", tint: Theme.green) { timer.startStopwatch() }
            }
        case .pomodoro:
            VStack(alignment: .leading, spacing: 8) {
                Text("\(settings.pomodoroFocusMinutes) min focus · \(settings.pomodoroShortBreakMinutes) min breaks · long break every \(settings.pomodoroSessions)")
                    .font(.notch(12))
                    .foregroundStyle(Theme.tertiary)
                PillButton(title: "Start Focus", symbol: "brain.head.profile", tint: Theme.red) { timer.startPomodoro() }
            }
        }
    }
}

private struct TimerDial: View {
    let engine: TimerEngine

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = engine.isRunning ? context.date : Date()
            let time = engine.displayTime(at: now)
            let progress = engine.countsDown ? 1 - engine.progress(at: now) : (time.truncatingRemainder(dividingBy: 60) / 60)
            ZStack {
                ProgressRing(progress: engine.isActive || engine.status == .finished ? progress : 1, lineWidth: 8, tint: engine.isActive ? engine.tint : Theme.quaternary)
                    .animation(.linear(duration: engine.isRunning ? 1 : 0.3), value: progress)
                VStack(spacing: 2) {
                    Text(BrimFormat.clock(time, roundingUp: engine.countsDown))
                        .font(.notch(time >= 3600 ? 24 : 31, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(countsDown: engine.countsDown))
                        .animation(.snappy(duration: 0.3), value: Int(time))
                    Text(caption)
                        .font(.notch(11, weight: .medium))
                        .foregroundStyle(engine.isActive ? engine.tint : Theme.tertiary)
                }
            }
            .opacity(engine.status == .paused ? 0.7 : 1)
        }
    }

    private var caption: String {
        switch engine.status {
        case .idle: return "Ready"
        case .finished: return "Done"
        case .paused: return "Paused"
        case .running:
            switch engine.mode {
            case .countdown: return "Timer"
            case .stopwatch: return "Stopwatch"
            case .pomodoro:
                switch engine.phase {
                case .focus: return "Focus \(engine.completedFocusSessions + 1)"
                case .shortBreak: return "Short break"
                case .longBreak: return "Long break"
                }
            }
        }
    }
}

private struct RunningControls: View {
    let engine: TimerEngine
    @Environment(TimerService.self) private var timer
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if engine.status == .finished {
                    PillButton(title: "Restart", symbol: "arrow.counterclockwise", tint: Theme.orange) {
                        timer.startCountdown(seconds: timer.lastCountdown)
                    }
                } else {
                    PillButton(
                        title: engine.isRunning ? "Pause" : "Resume",
                        symbol: engine.isRunning ? "pause.fill" : "play.fill",
                        tint: engine.tint.opacity(0.85)
                    ) { timer.togglePause() }
                }
                if engine.countsDown {
                    PillButton(title: "+1 min", symbol: "plus") { timer.addMinute() }
                }
                if engine.mode == .pomodoro {
                    PillButton(title: "Skip", symbol: "forward.end.fill") { timer.skip() }
                }
                PillButton(title: engine.status == .finished ? "Clear" : "Stop", symbol: "stop.fill", tint: Theme.control) { timer.stop() }
            }
            if engine.mode == .pomodoro {
                HStack(spacing: 5) {
                    ForEach(0..<max(1, settings.pomodoroSessions), id: \.self) { index in
                        Circle()
                            .fill(index < engine.completedFocusSessions % max(1, settings.pomodoroSessions) ? Theme.red : Theme.quaternary)
                            .frame(width: 7, height: 7)
                    }
                    Text("\(engine.completedFocusSessions) done")
                        .font(.notch(11))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.leading, 4)
                }
            }
        }
    }
}

private struct ModePicker: View {
    let selection: TimerMode
    let onSelect: (TimerMode) -> Void
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            segment(.countdown, "Timer", "timer")
            segment(.stopwatch, "Stopwatch", "stopwatch")
            segment(.pomodoro, "Focus", "brain.head.profile")
        }
        .padding(3)
        .background(Capsule().fill(Theme.card))
    }

    private func segment(_ mode: TimerMode, _ title: String, _ symbol: String) -> some View {
        Button { onSelect(mode) } label: {
            Label(title, systemImage: symbol)
                .font(.notch(11.5, weight: .semibold))
                .foregroundStyle(selection == mode ? .white : Theme.tertiary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background {
                    if selection == mode {
                        Capsule().fill(Color.white.opacity(0.16)).matchedGeometryEffect(id: "mode", in: namespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.94))
    }
}

private struct PresetChip: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.notch(12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(width: 60, height: 30)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? Theme.orange.opacity(0.35) : Theme.card))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.9))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
