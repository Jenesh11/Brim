import BrimCore
import SwiftUI

/// A dashboard of cards. Which cards appear, and in what order, is set in Settings › Home.
struct HomeView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 10) {
            ForEach(settings.visibleHomeCards) { card in
                Group {
                    switch card {
                    case .nowPlaying: HomeMediaCard()
                    case .weather: WeatherCard()
                    case .camera: CameraCard()
                    case .upNext: UpNextCard()
                    case .device: DeviceCard()
                    case .timer: TimerCard()
                    }
                }
                .frame(maxWidth: card == .nowPlaying ? 320 : .infinity, maxHeight: .infinity)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(Motion.animation(.content, settings), value: settings.visibleHomeCards)
    }
}

/// Card title row: an icon, a name, and an optional chevron that opens more.
private struct CardHeader: View {
    let symbol: String
    let title: String
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
            Text(title).font(.notch(11.5, weight: .semibold))
            Spacer(minLength: 4)
            if let action {
                Button(action: action) {
                    Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .bold))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
        .foregroundStyle(Theme.secondary)
    }
}

// MARK: - Now Playing

private struct HomeMediaCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(AudioService.self) private var audio
    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.notchNamespace) private var namespace
    @State private var hovering = false

    var body: some View {
        Group {
            if let snapshot = nowPlaying.snapshot, snapshot.hasTrack {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        ArtworkView(image: nowPlaying.artwork, size: 46, cornerRadius: 10, glow: nil, isPlaying: snapshot.isPlaying)
                            .matchedInNotch("artwork", in: namespace)
                            .onTapGesture { model.select(.nowPlaying) }
                        VStack(alignment: .leading, spacing: 1) {
                            MarqueeText(text: snapshot.title, font: .notch(13.5, weight: .bold), height: 17)
                            MarqueeText(text: snapshot.artist, font: .notch(11, weight: .medium), color: Theme.secondary, height: 14)
                        }
                        AudioBars(isPlaying: snapshot.isPlaying, tint: settings.tintWithArtwork ? nowPlaying.artworkColor : .white, maxHeight: 13)
                        NotchMenuButton(makeMenu: { NotchMenus.outputs(env) }) {
                            HeaderGlyph(symbol: audio.outputDevices.first(where: \.isDefault)?.symbol ?? "airplayaudio", size: 11)
                        }
                    }
                    Spacer(minLength: 4)
                    PlaybackProgress(snapshot: snapshot)
                    Spacer(minLength: 2)
                    HStack(spacing: 0) {
                        if snapshot.shuffleEnabled != nil {
                            IconButton(symbol: "shuffle", size: 10.5, diameter: 24, isActive: snapshot.shuffleEnabled == true) { nowPlaying.toggleShuffle() }
                        }
                        Spacer(minLength: 0)
                        TransportButton(symbol: "backward.fill", size: 13, diameter: 30) { nowPlaying.previousTrack() }
                        TransportButton(symbol: snapshot.isPlaying ? "pause.fill" : "play.fill", size: 19, diameter: 36) { nowPlaying.togglePlayPause() }
                        TransportButton(symbol: "forward.fill", size: 13, diameter: 30) { nowPlaying.nextTrack() }
                        Spacer(minLength: 0)
                        if let repeatMode = snapshot.repeatMode {
                            IconButton(symbol: repeatMode == .one ? "repeat.1" : "repeat", size: 10.5, diameter: 24, isActive: repeatMode != .off) { nowPlaying.toggleRepeat() }
                        }
                    }
                    Spacer(minLength: 2)
                    HStack(spacing: 7) {
                        Image(systemName: "speaker.fill").font(.system(size: 9)).foregroundStyle(Theme.tertiary)
                        ValueSlider(value: Double(audio.isOutputMuted ? 0 : audio.volume)) { audio.setVolume(Float($0)) }
                    }
                }
                .animation(Motion.animation(.content, settings), value: snapshot.isPlaying)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    CardHeader(symbol: "music.note", title: "Now Playing")
                    Spacer(minLength: 0)
                    Text("Nothing playing").font(.notch(14, weight: .semibold)).foregroundStyle(.white)
                    Text("Play something in Music, Spotify or your browser.")
                        .font(.notch(11))
                        .foregroundStyle(Theme.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .notchCard(padding: 11, hovering: hovering)
        .trackingHover($hovering)
    }
}

// MARK: - Weather

private struct WeatherCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(WeatherService.self) private var weather
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardHeader(symbol: "cloud.sun.fill", title: "Weather") { openSettings() }
            if let report = weather.report {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(temperature(report.temperature))
                            .font(.notch(30, weight: .semibold))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text(report.condition.description)
                            .font(.notch(11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: report.condition.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 26))
                }
                Text("H \(temperature(report.high))  L \(temperature(report.low)) · Feels \(temperature(report.feelsLike))")
                    .font(.notch(10.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                HStack(spacing: 0) {
                    ForEach(report.days.dropFirst().prefix(3)) { day in
                        VStack(spacing: 2) {
                            Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.notch(9.5, weight: .semibold))
                                .foregroundStyle(Theme.tertiary)
                            Image(systemName: day.condition.symbol)
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 12))
                            Text(temperature(day.high))
                                .font(.notch(10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Text(weather.placeName)
                    .font(.notch(9.5, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            } else {
                Spacer(minLength: 0)
                switch weather.status {
                case .loading, .locating:
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).tint(.white)
                        Text(weather.status == .locating ? "Finding you…" : "Loading…").font(.notch(11.5, weight: .semibold)).foregroundStyle(Theme.secondary)
                    }
                case .failed(let message):
                    Text(message).font(.notch(11.5, weight: .semibold)).foregroundStyle(.white)
                    Button("Weather Settings…", action: openSettings)
                        .buttonStyle(.plain)
                        .font(.notch(11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                default:
                    Text("Location off").font(.notch(12.5, weight: .semibold)).foregroundStyle(.white)
                    Button("Use My Location") { weather.useCurrentLocation() }
                        .buttonStyle(.plain)
                        .font(.notch(11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Button("Choose a City…", action: openSettings)
                        .buttonStyle(.plain)
                        .font(.notch(11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(padding: 11)
        .onAppear { weather.refreshIfStale() }
        .animation(.smooth(duration: 0.3), value: weather.report)
    }

    private func temperature(_ value: Double) -> String {
        "\(Int(value.rounded()))°"
    }

    private func openSettings() {
        env.notch.close()
        env.showSettings(.weatherCalendar)
    }
}

// MARK: - Camera

private struct CameraCard: View {
    @State private var mirror = CameraMirror()
    @State private var running = false
    @State private var denied = false
    @State private var hovering = false

    var body: some View {
        ZStack {
            if running {
                CameraPreview(session: mirror.session)
                    .transition(.opacity)
            } else {
                VStack(spacing: 7) {
                    Image(systemName: denied ? "video.slash.fill" : "camera.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(hovering ? 0.95 : 0.7))
                        .symbolEffect(.bounce, value: hovering)
                    Text(denied ? "Camera access is off" : "Camera")
                        .font(.notch(12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    if !denied {
                        Text("Tap to check how you look")
                            .font(.notch(10))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(hovering && !running ? Theme.cardHover : Theme.card))
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.cardStroke))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .trackingHover($hovering)
        .onTapGesture { toggle() }
        .onDisappear {
            mirror.stop()
            running = false
        }
        .animation(.easeInOut(duration: 0.3), value: running)
    }

    private func toggle() {
        if running {
            mirror.stop()
            running = false
            return
        }
        Task {
            let started = await mirror.start()
            denied = !started
            running = started
        }
    }
}

// MARK: - Up Next

private struct UpNextCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(CalendarService.self) private var calendar
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardHeader(symbol: "calendar", title: "Up Next") {
                if let url = URL(string: "ical://") { NSWorkspace.shared.open(url) }
            }
            if calendar.hasAccess {
                if calendar.events.isEmpty {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nothing coming up").font(.notch(12.5, weight: .semibold)).foregroundStyle(.white)
                        Text("Enjoy the free time.").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                    }
                    Spacer(minLength: 0)
                } else {
                    ForEach(calendar.events.prefix(3)) { event in
                        EventRow(event: event, timeFormat: settings.timeFormat)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(size: 14)).foregroundStyle(Theme.tertiary)
                    Button(calendar.canRequest ? "Allow Calendar Access" : "Open Privacy Settings") {
                        if calendar.canRequest {
                            calendar.requestAccess()
                        } else {
                            env.permissions.openSettings(.calendar)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.notch(11, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(padding: 11)
        .onAppear { calendar.refresh() }
    }
}

private struct EventRow: View {
    let event: CalendarService.Event
    let timeFormat: TimeFormat

    var body: some View {
        HStack(spacing: 7) {
            Capsule().fill(event.color).frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.notch(11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(timeText).font(.notch(10)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            Spacer(minLength: 2)
            if let join = event.joinURL {
                Button("Join") { NSWorkspace.shared.open(join) }
                    .buttonStyle(.plain)
                    .font(.notch(10, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .frame(height: 19)
                    .background(Capsule().fill(Theme.green))
            }
        }
    }

    private var timeText: String {
        if event.isAllDay { return "All day" }
        let now = Date()
        if event.start <= now { return "Now · until \(timeFormat.string(from: event.end))" }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        let prefix = Calendar.current.isDateInToday(event.start) ? "" : "Tomorrow "
        if minutes < 60 { return "In \(max(1, minutes)) min" }
        return prefix + timeFormat.string(from: event.start)
    }
}

// MARK: - Battery & System

private struct DeviceCard: View {
    @Environment(BatteryService.self) private var battery
    @Environment(SystemStatsService.self) private var stats

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if battery.hasBattery {
                HStack(spacing: 10) {
                    ZStack {
                        ProgressRing(progress: Double(battery.level) / 100, lineWidth: 4.5, tint: battery.tintColor == .white ? Theme.green : battery.tintColor)
                        Image(systemName: battery.isCharging ? "bolt.fill" : "battery.100percent")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(battery.tintColor)
                    }
                    .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(battery.level)%")
                            .font(.notch(16, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText(value: Double(battery.level)))
                        Text(caption).font(.notch(10)).foregroundStyle(Theme.tertiary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            MiniMeter(title: "CPU", value: stats.cpuUsage, tint: Theme.accent)
            MiniMeter(title: "Memory", value: stats.memoryFraction, tint: Theme.green)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(padding: 11)
        .onAppear { stats.beginSampling() }
        .onDisappear { stats.endSampling() }
    }

    private var caption: String {
        if let minutes = battery.minutesRemaining {
            let time = BrimFormat.compactDuration(Double(minutes) * 60)
            return battery.isCharging ? "Full in \(time)" : "\(time) left"
        }
        if battery.isCharging { return "Charging" }
        return battery.isPluggedIn ? "On power" : "On battery"
    }
}

private struct MiniMeter: View {
    let title: String
    let value: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.notch(10, weight: .medium)).foregroundStyle(Theme.tertiary)
                Spacer()
                Text(BrimFormat.percent(value))
                    .font(.notch(10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
                    .contentTransition(.numericText())
            }
            LevelBar(value: value, tint: tint, height: 4)
        }
        .animation(.smooth(duration: 0.5), value: value)
    }
}

// MARK: - Timer

private struct TimerCard: View {
    @Environment(TimerService.self) private var timer
    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let engine = timer.engine
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(symbol: "timer", title: "Timer") { model.select(.timer) }
            if engine.isActive {
                HStack(spacing: 10) {
                    TimerGlyph(engine: engine).scaleEffect(1.5).frame(width: 28)
                    TimerReadout(engine: engine, size: 22)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    PillButton(title: engine.isRunning ? "Pause" : "Resume", symbol: engine.isRunning ? "pause.fill" : "play.fill") { timer.togglePause() }
                    PillButton(title: "Stop", symbol: "stop.fill") { timer.stop() }
                }
            } else {
                Spacer(minLength: 0)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(settings.timerPresets.prefix(4), id: \.self) { minutes in
                        Button("\(minutes)m") { timer.startCountdown(seconds: TimeInterval(minutes * 60)) }
                            .buttonStyle(.plain)
                            .font(.notch(12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(padding: 11)
    }
}
