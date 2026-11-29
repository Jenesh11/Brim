import BrimCore
import SwiftUI

/// The closed notch and its live activities: album art with an equaliser while music
/// plays, a running timer, and transient HUDs for volume, charging, unlock and more.
struct ClosedNotchView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NotchModel.self) private var model
    @Environment(ActivityCenter.self) private var activities
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(TimerService.self) private var timer
    @Environment(CaptureService.self) private var capture
    @Environment(CleaningService.self) private var cleaning
    @Environment(AppSettings.self) private var settings
    @Environment(\.notchNamespace) private var namespace

    var body: some View {
        let activity = activities.current
        let layout = model.closedLayout
        let height = model.metrics.notchSize.height

        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ZStack {
                    leading(activity, height: height)
                        .id(leadingKey(activity))
                        .transition(.activitySwap)
                }
                .frame(width: layout.side, height: height)

                Spacer(minLength: 0)

                ZStack {
                    trailing(activity, height: height)
                        .id(trailingKey(activity))
                        .transition(.activitySwap)
                }
                .frame(width: layout.side, height: height)
            }
            .frame(height: height)

            if layout.bottom > 0 {
                bottomRow(activity)
                    .frame(height: layout.bottom)
                    .padding(.horizontal, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.open() }
        .contextMenu {
            Button("Open Brim") { model.open() }
            Button("Settings…") { env.showSettings() }
            Divider()
            Button("Quit Brim") { env.quit() }
        }
    }

    // MARK: Slots

    private func leadingKey(_ activity: ClosedActivity) -> String {
        switch activity {
        case .idle: "idle"
        case .music, .musicAndTimer: "art"
        case .timer: "timer"
        case .recording: "recording"
        case .keyboardLocked: "keyboard"
        case .hud(let hud):
            switch hud {
            case .trackChanged, .songFound: hud == .trackChanged ? "art" : "song"
            case .notification(let notice): "notification-\(notice.id)"
            default: hud.kind
            }
        }
    }

    private func trailingKey(_ activity: ClosedActivity) -> String {
        switch activity {
        case .idle: "idle"
        case .music: "bars"
        case .timer, .musicAndTimer: "time"
        case .recording: "recordingTime"
        case .keyboardLocked: "keyboardTime"
        case .hud(let hud): hud == .trackChanged ? "bars" : hud.kind
        }
    }

    @ViewBuilder
    private func leading(_ activity: ClosedActivity, height: CGFloat) -> some View {
        let art = max(18, height - 14)
        switch activity {
        case .idle:
            Color.clear
        case .music, .musicAndTimer, .hud(.trackChanged):
            ArtworkView(image: nowPlaying.artwork, size: art, cornerRadius: 6, glow: nil, isPlaying: true)
                .matchedInNotch("artwork", in: namespace)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
        case .timer:
            TimerGlyph(engine: timer.engine)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
        case .recording:
            HStack(spacing: 5) {
                Circle().fill(Theme.red).frame(width: 8, height: 8)
                    .modifier(Pulse())
                Text("REC").font(.notch(10.5, weight: .heavy)).foregroundStyle(Theme.red)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12)
        case .keyboardLocked:
            Image(systemName: "keyboard.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
        case .hud(let hud):
            hudLeading(hud)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
        }
    }

    @ViewBuilder
    private func trailing(_ activity: ClosedActivity, height: CGFloat) -> some View {
        switch activity {
        case .idle:
            Color.clear
        case .music, .hud(.trackChanged):
            if settings.showVisualizer {
                AudioBars(isPlaying: nowPlaying.isPlaying, tint: musicTint, maxHeight: 13)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 12)
            }
        case .timer, .musicAndTimer:
            TimerReadout(engine: timer.engine, size: 13)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 12)
        case .recording:
            CountUp(since: capture.recordingStartedAt ?? Date())
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 12)
        case .keyboardLocked:
            CountDown(until: cleaning.keyboardLockedUntil ?? Date())
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 12)
        case .hud(let hud):
            hudTrailing(hud)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 12)
        }
    }

    private var musicTint: Color {
        settings.tintWithArtwork ? nowPlaying.artworkColor : .white
    }

    // MARK: HUDs

    @ViewBuilder
    private func hudLeading(_ hud: NotchHUD) -> some View {
        switch hud {
        case .volume(let level, let muted):
            Image(systemName: muted || level == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: Double(level))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
        case .charging(_, let isCharging):
            Image(systemName: "bolt.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(isCharging ? Theme.green : .white)
                .symbolEffect(.bounce, value: isCharging)
        case .unplugged:
            Image(systemName: "powerplug.portrait.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.secondary)
        case .batteryLow:
            Image(systemName: "battery.25percent").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.red)
        case .batteryFull:
            Image(systemName: "battery.100percent.bolt").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.green)
        case .timerDone:
            Image(systemName: "timer").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.orange)
                .symbolEffect(.bounce, options: .repeat(3), value: hud)
        case .unlocked:
            Image(systemName: "lock.open.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .symbolEffect(.bounce, value: hud)
        case .listening:
            Image(systemName: "shazam.logo.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                .symbolEffect(.pulse, options: .repeating)
        case .songFound:
            Image(systemName: "shazam.logo.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
        case .status(let symbol, _, let tint):
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint.color)
        case .notification(let notice):
            AppIcon(bundleID: notice.bundleID, appName: notice.appName)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        case .trackChanged, .greeting:
            EmptyView()
        }
    }

    @ViewBuilder
    private func hudTrailing(_ hud: NotchHUD) -> some View {
        switch hud {
        case .volume(let level, let muted):
            LevelBar(value: muted ? 0 : Double(level), tint: .white, height: 5)
                .frame(width: 48)
                .animation(.spring(response: 0.25, dampingFraction: 0.85), value: level)
        case .charging(let level, _), .unplugged(let level), .batteryLow(let level):
            Text("\(level)%")
                .font(.notch(13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(hud.isLowBattery ? Theme.red : .white)
                .contentTransition(.numericText(value: Double(level)))
        case .batteryFull:
            Text("100%").font(.notch(13, weight: .semibold)).foregroundStyle(Theme.green)
        case .timerDone:
            Text("Done").font(.notch(13, weight: .semibold)).foregroundStyle(Theme.orange)
        case .unlocked:
            EmptyView()
        case .listening:
            AudioBars(isPlaying: true, tint: Theme.accent, barCount: 3, maxHeight: 12)
        case .songFound:
            Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.green)
        case .status(_, let text, let tint):
            Text(text).font(.notch(12, weight: .semibold)).foregroundStyle(tint.color).lineLimit(1)
        case .notification(let notice):
            Text(notice.appName.isEmpty ? "Now" : notice.appName)
                .font(.notch(11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 6)
        case .trackChanged, .greeting:
            EmptyView()
        }
    }

    @ViewBuilder
    private func bottomRow(_ activity: ClosedActivity) -> some View {
        switch activity {
        case .hud(.trackChanged):
            MarqueeText(
                text: [nowPlaying.title, nowPlaying.artist].filter { !$0.isEmpty }.joined(separator: " — "),
                font: .notch(12, weight: .semibold),
                color: .white.opacity(0.92),
                height: 18
            )
            .padding(.bottom, 6)
        case .hud(.songFound(let title, let artist)):
            MarqueeText(
                text: [title, artist].filter { !$0.isEmpty }.joined(separator: " — "),
                font: .notch(12, weight: .semibold),
                height: 18
            )
            .padding(.bottom, 6)
        case .hud(.timerDone(let title)):
            HStack(spacing: 8) {
                Text(title).font(.notch(12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 4)
                PillButton(title: "+1 min", tint: Theme.control) {
                    timer.addMinute()
                    activities.dismiss(kind: "timerDone")
                }
                PillButton(title: "Dismiss", tint: Theme.orange.opacity(0.9)) {
                    timer.dismissFinished()
                    activities.dismiss(kind: "timerDone")
                }
            }
            .padding(.bottom, 8)
        case .recording:
            HStack {
                Text("Recording the screen").font(.notch(11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                Spacer(minLength: 4)
                PillButton(title: "Stop", symbol: "stop.fill", tint: Theme.red.opacity(0.9)) { capture.stopRecording() }
            }
            .padding(.bottom, 6)
        case .keyboardLocked:
            HStack {
                Text("Keyboard paused for cleaning · ⌘⎋ ends").font(.notch(11, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                Spacer(minLength: 4)
                Button("Done") { cleaning.unlockKeyboard() }
                    .buttonStyle(.plain)
                    .font(.notch(11, weight: .bold))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.bottom, 6)
        case .hud(.notification(let notice)):
            NotificationCard(notice: notice) {
                if notice.opensUpdates {
                    env.showSettings(.about)
                } else {
                    env.notifications.open(id: notice.id, bundleID: notice.bundleID, appName: notice.appName)
                }
                activities.dismiss(kind: "notification")
            }
            .id(notice.id)
            .transition(.modifier(active: SoftAppear(offset: CGSize(width: 0, height: -6), blur: 4, opacity: 0), identity: SoftAppear()))
        case .hud(.greeting(let text)):
            Text(text)
                .font(.notch(15, weight: .bold))
                .foregroundStyle(.white)
                .id(text)
                .transition(.modifier(active: SoftAppear(offset: CGSize(width: 0, height: 6), blur: 6, opacity: 0), identity: SoftAppear()))
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
        default:
            EmptyView()
        }
    }
}

/// Seconds since a moment, for recordings.
private struct CountUp: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(BrimFormat.clock(context.date.timeIntervalSince(since)))
                .font(.notch(12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }
}

/// Seconds left, for keyboard cleaning.
private struct CountDown: View {
    let until: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text("\(max(0, Int(until.timeIntervalSince(context.date).rounded())))s")
                .font(.notch(12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
        }
    }
}

/// A gentle breathing pulse.
private struct Pulse: ViewModifier {
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.35 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

extension NotchHUD {
    var isLowBattery: Bool {
        if case .batteryLow = self { return true }
        return false
    }
}

/// Remaining (or elapsed) time, re-rendered once a second only while running.
struct TimerReadout: View {
    let engine: TimerEngine
    var size: CGFloat
    var weight: Font.Weight = .semibold

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let time = engine.displayTime(at: engine.isRunning ? context.date : Date())
            Text(BrimFormat.clock(time, roundingUp: engine.countsDown))
                .font(.notch(size, weight: weight))
                .monospacedDigit()
                .foregroundStyle(engine.tint)
                .contentTransition(.numericText(countsDown: engine.countsDown))
                .animation(.snappy(duration: 0.3), value: Int(time))
        }
    }
}

/// A tiny progress ring for the closed notch.
struct TimerGlyph: View {
    let engine: TimerEngine

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ZStack {
                ProgressRing(progress: engine.countsDown ? 1 - engine.progress(at: context.date) : 1, lineWidth: 2.5, tint: engine.tint)
                    .animation(.linear(duration: 1), value: engine.progress(at: context.date))
                Image(systemName: engine.mode == .stopwatch ? "stopwatch.fill" : (engine.phase.isBreak ? "cup.and.saucer.fill" : "timer"))
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(engine.tint)
            }
            .frame(width: 17, height: 17)
            .opacity(engine.status == .paused ? 0.55 : 1)
        }
    }
}

extension TimerEngine {
    /// Colour coding: orange countdowns, green stopwatch, red focus, teal breaks.
    var tint: Color {
        switch mode {
        case .countdown: Theme.orange
        case .stopwatch: Theme.green
        case .pomodoro: phase.isBreak ? Color(red: 0.35, green: 0.85, blue: 0.85) : Theme.red
        }
    }
}

/// A notification's message under the closed notch: who or what it's about, the message
/// on up to two lines, and a click that opens the conversation.
private struct NotificationCard: View {
    let notice: NotchNotice
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(notice.title.isEmpty ? notice.appName : notice.title)
                    .font(.notch(13, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(hovering ? "Open" : "now")
                    .font(.notch(10.5, weight: .semibold))
                    .foregroundStyle(hovering ? Theme.accent : .white.opacity(0.4))
                    .contentTransition(.opacity)
            }
            if !notice.body.isEmpty {
                Text(notice.body)
                    .font(.notch(12))
                    .foregroundStyle(.white.opacity(0.74))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 1)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hovering = inside } }
        .onTapGesture(perform: open)
        .help("Open in \(notice.appName.isEmpty ? "the app" : notice.appName)")
    }
}
