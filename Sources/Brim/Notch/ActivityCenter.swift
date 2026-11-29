import Observation
import SwiftUI

/// Short-lived notices shown on the closed notch.
enum NotchHUD: Equatable {
    case volume(level: Float, muted: Bool)
    case charging(level: Int, isCharging: Bool)
    case unplugged(level: Int)
    case batteryLow(level: Int)
    case batteryFull
    case timerDone(title: String)
    case trackChanged
    case unlocked
    case listening
    case songFound(title: String, artist: String)
    case status(symbol: String, text: String, tint: HUDTint)
    case greeting(String)
    case notification(NotchNotice)

    /// How long it stays up. Zero means until dismissed.
    var duration: TimeInterval {
        switch self {
        case .volume: 1.6
        case .charging, .unplugged, .batteryFull: 3
        case .batteryLow: 4.5
        case .timerDone: 12
        case .trackChanged: 3.4
        case .unlocked: 1.8
        case .listening: 0
        case .songFound: 6
        case .status: 1.8
        case .greeting: 0.6
        case .notification(let notice): notice.body.count > 60 ? 7 : 5.5
        }
    }

    /// Identity of the kind of notice, ignoring values like the volume level, so the
    /// notch animates between kinds but updates in place within one.
    var kind: String {
        switch self {
        case .volume: "volume"
        case .charging, .unplugged, .batteryLow, .batteryFull: "battery"
        case .timerDone: "timerDone"
        case .trackChanged: "track"
        case .unlocked: "unlocked"
        case .listening: "listening"
        case .songFound: "songFound"
        case .status(let symbol, _, _): "status-\(symbol)"
        case .greeting: "greeting"
        case .notification: "notification"
        }
    }
}

/// A notification mirrored on the closed notch.
struct NotchNotice: Equatable {
    let id: String
    let bundleID: String
    let appName: String
    let title: String
    let body: String
    /// Brim's own news (an update): a click opens Settings › About instead of an app.
    var opensUpdates = false
}

enum HUDTint: Equatable {
    case white, green, red, orange, yellow, accent

    var color: Color {
        switch self {
        case .white: .white
        case .green: Theme.green
        case .red: Theme.red
        case .orange: Theme.orange
        case .yellow: Theme.yellow
        case .accent: Theme.accent
        }
    }
}

/// What the closed notch is showing right now.
enum ClosedActivity: Equatable {
    case idle
    case music
    case timer
    case musicAndTimer
    case recording
    case keyboardLocked
    case hud(NotchHUD)

    var isIdle: Bool { self == .idle }
}

/// How far a live activity widens and deepens the closed notch.
struct ClosedLayout: Equatable {
    var side: CGFloat
    var bottom: CGFloat

    static let zero = ClosedLayout(side: 0, bottom: 0)
}

/// Decides what the closed notch shows: a transient HUD if one is up, otherwise
/// persistent activities (music, a running timer), otherwise nothing.
@MainActor
@Observable
final class ActivityCenter {
    private(set) var hud: NotchHUD?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let nowPlaying: NowPlayingService
    @ObservationIgnored private let timer: TimerService
    @ObservationIgnored private let capture: CaptureService
    @ObservationIgnored private let cleaning: CleaningService
    @ObservationIgnored private var hideWork: DispatchWorkItem?

    init(settings: AppSettings, nowPlaying: NowPlayingService, timer: TimerService, capture: CaptureService, cleaning: CleaningService) {
        self.settings = settings
        self.nowPlaying = nowPlaying
        self.timer = timer
        self.capture = capture
        self.cleaning = cleaning
    }

    var current: ClosedActivity {
        if let hud { return .hud(hud) }
        if cleaning.isKeyboardLocked { return .keyboardLocked }
        if capture.isRecording { return .recording }
        let music = settings.musicActivity && nowPlaying.hasTrack && nowPlaying.isPlaying
        let timing = settings.timerActivity && timer.isActive
        switch (music, timing) {
        case (true, true): return .musicAndTimer
        case (true, false): return .music
        case (false, true): return .timer
        case (false, false): return .idle
        }
    }

    func layout(for activity: ClosedActivity, notchHeight height: CGFloat) -> ClosedLayout {
        let musicSide = max(34, height + 2)
        switch activity {
        case .idle: return .zero
        case .music: return ClosedLayout(side: musicSide, bottom: 0)
        case .timer, .musicAndTimer: return ClosedLayout(side: 60, bottom: 0)
        case .recording: return ClosedLayout(side: 58, bottom: 34)
        case .keyboardLocked: return ClosedLayout(side: 52, bottom: 30)
        case .hud(let hud):
            switch hud {
            case .volume: return ClosedLayout(side: 78, bottom: 0)
            case .charging, .unplugged, .batteryLow, .batteryFull: return ClosedLayout(side: 64, bottom: 0)
            case .timerDone: return ClosedLayout(side: 48, bottom: 38)
            case .trackChanged: return ClosedLayout(side: musicSide, bottom: 28)
            case .unlocked: return ClosedLayout(side: 38, bottom: 0)
            case .listening: return ClosedLayout(side: musicSide, bottom: 0)
            case .songFound: return ClosedLayout(side: musicSide, bottom: 28)
            case .status: return ClosedLayout(side: 62, bottom: 0)
            case .greeting: return ClosedLayout(side: 26, bottom: 30)
            case .notification(let notice):
                // Wide enough for an app name beside the camera, deep enough for two
                // lines of message.
                let twoLines = notice.body.count > 40 || notice.body.contains("\n")
                return ClosedLayout(side: 66, bottom: notice.body.isEmpty ? 34 : (twoLines ? 62 : 48))
            }
        }
    }

    /// Shows a notice, replacing any current one.
    func show(_ hud: NotchHUD, duration: TimeInterval? = nil) {
        hideWork?.cancel()
        hideWork = nil
        withAnimation(Motion.animation(.peek, settings)) {
            self.hud = hud
        }
        let seconds = duration ?? hud.duration
        guard seconds > 0 else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.dismiss() }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Says hello in a few languages, one after another, when Brim starts.
    func playGreeting() {
        let greetings = ["Hello", "Hola", "Bonjour", "Ciao", "नमस्ते", "こんにちは", "안녕하세요", "Olá", "مرحبا", "Hallo"]
        Task { @MainActor [weak self] in
            for greeting in greetings {
                guard let self else { return }
                self.show(.greeting(greeting), duration: 0.9)
                try? await Task.sleep(nanoseconds: 520_000_000)
            }
        }
    }

    /// Hides the current notice, or only one of a given kind.
    func dismiss(kind: String? = nil) {
        guard let hud, kind == nil || hud.kind == kind else { return }
        hideWork?.cancel()
        hideWork = nil
        withAnimation(Motion.animation(.peek, settings)) {
            self.hud = nil
        }
    }
}
