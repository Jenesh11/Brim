import BrimCore
import SwiftUI

/// The full player: transport, scrubbing, favourite, shuffle/repeat, output and volume on
/// the left; synced lyrics (or big artwork) on the right.
struct NowPlayingView: View {
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(AppSettings.self) private var settings
    @Environment(\.notchNamespace) private var namespace

    var body: some View {
        if let snapshot = nowPlaying.snapshot, snapshot.hasTrack {
            HStack(spacing: 20) {
                if settings.syncedLyrics {
                    PlayerColumn(snapshot: snapshot, compactArtwork: true)
                        .frame(width: 360)
                    LyricsPanel(snapshot: snapshot)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity.combined(with: .offset(x: 16)))
                } else {
                    ArtworkView(
                        image: nowPlaying.artwork,
                        size: 150,
                        cornerRadius: 20,
                        glow: settings.artworkGlow ? nowPlaying.artworkColor : nil,
                        isPlaying: snapshot.isPlaying
                    )
                    .matchedInNotch("artwork", in: namespace)
                    .onTapGesture { nowPlaying.openSourceApp() }
                    PlayerColumn(snapshot: snapshot, compactArtwork: false)
                        .frame(maxWidth: .infinity)
                }
            }
            .animation(Motion.animation(.content, settings), value: settings.syncedLyrics)
            .animation(Motion.animation(.content, settings), value: snapshot.isPlaying)
            .onAppear { nowPlaying.refreshFavorite() }
            .onChange(of: nowPlaying.trackChangeCount) { nowPlaying.refreshFavorite() }
        } else {
            NothingPlayingView()
        }
    }
}

/// Title, progress, transport, extras and volume.
private struct PlayerColumn: View {
    let snapshot: NowPlayingSnapshot
    let compactArtwork: Bool

    @Environment(AppEnvironment.self) private var env
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(AudioService.self) private var audio
    @Environment(AppSettings.self) private var settings
    @Environment(\.notchNamespace) private var namespace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if compactArtwork {
                    ArtworkView(image: nowPlaying.artwork, size: 56, cornerRadius: 12, glow: nil, isPlaying: snapshot.isPlaying)
                        .matchedInNotch("artwork", in: namespace)
                        .onTapGesture { nowPlaying.openSourceApp() }
                        .help("Open \(nowPlaying.sourceAppName ?? "the player")")
                }
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: snapshot.title, font: .notch(15.5, weight: .bold), height: 20)
                    MarqueeText(text: snapshot.artist.isEmpty ? snapshot.album : snapshot.artist, font: .notch(12.5, weight: .medium), color: Theme.secondary, height: 16)
                }
                .id(nowPlaying.trackChangeCount)
                .transition(.opacity.combined(with: .offset(y: 4)))
                Button {
                    withAnimation(Motion.animation(.content, settings)) { settings.syncedLyrics.toggle() }
                } label: {
                    HeaderGlyph(symbol: "quote.bubble.fill", size: 12, isActive: settings.syncedLyrics)
                }
                .buttonStyle(PressableStyle())
                .help(settings.syncedLyrics ? "Hide lyrics" : "Show lyrics")
                AudioBars(isPlaying: snapshot.isPlaying, tint: settings.tintWithArtwork ? nowPlaying.artworkColor : .white, maxHeight: 14)
            }
            Spacer(minLength: 6)
            PlaybackProgress(snapshot: snapshot)
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                NotchMenuButton(makeMenu: { NotchMenus.track(env) }) {
                    HeaderGlyph(symbol: "ellipsis", size: 12)
                        .background(Circle().fill(Theme.control))
                }
                if snapshot.shuffleEnabled != nil {
                    IconButton(symbol: "shuffle", size: 11.5, isActive: snapshot.shuffleEnabled == true, help: "Shuffle") { nowPlaying.toggleShuffle() }
                }
                Spacer(minLength: 0)
                TransportButton(symbol: "backward.fill", size: 16) { nowPlaying.previousTrack() }
                TransportButton(symbol: snapshot.isPlaying ? "pause.fill" : "play.fill", size: 24, diameter: 44) { nowPlaying.togglePlayPause() }
                TransportButton(symbol: "forward.fill", size: 16) { nowPlaying.nextTrack() }
                Spacer(minLength: 0)
                if let repeatMode = snapshot.repeatMode {
                    IconButton(symbol: repeatMode == .one ? "repeat.1" : "repeat", size: 11.5, isActive: repeatMode != .off, help: "Repeat") { nowPlaying.toggleRepeat() }
                }
                NotchMenuButton(makeMenu: { NotchMenus.outputs(env) }) {
                    HeaderGlyph(symbol: audio.outputDevices.first(where: \.isDefault)?.symbol ?? "airplayaudio", size: 12)
                }
                .help("Output: \(audio.outputDeviceName)")
            }
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                if settings.showFavoriteButton, nowPlaying.supportsFavorite {
                    Button { nowPlaying.toggleFavorite() } label: {
                        Image(systemName: nowPlaying.isFavorite == true ? "heart.fill" : "heart")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(nowPlaying.isFavorite == true ? Theme.red : Theme.secondary)
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.bounce, value: nowPlaying.isFavorite)
                            .frame(width: 20)
                    }
                    .buttonStyle(PressableStyle())
                    .help("Favourite in Music")
                }
                Button { audio.toggleOutputMute() } label: {
                    Image(systemName: audio.isOutputMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", variableValue: Double(audio.volume))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 18)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle())
                ValueSlider(value: Double(audio.isOutputMuted ? 0 : audio.volume)) { audio.setVolume(Float($0)) }
            }
        }
        .animation(Motion.animation(.content, settings), value: nowPlaying.trackChangeCount)
    }
}

/// Synced lyrics that follow the song. Click a line to jump to it.
struct LyricsPanel: View {
    let snapshot: NowPlayingSnapshot
    @Environment(LyricsService.self) private var lyrics

    var body: some View {
        ZStack {
            switch lyrics.state {
            case .synced(let synced):
                SyncedLyricsView(lyrics: synced, snapshot: snapshot)
            case .plain(let text):
                ScrollView(.vertical, showsIndicators: false) {
                    Text(text)
                        .font(.notch(13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                }
                .mask(Self.edgeFade)
            case .loading, .idle:
                LyricsMessage(symbol: "quote.bubble", text: "Finding lyrics…", busy: true)
            case .instrumental:
                LyricsMessage(symbol: "music.note", text: "Instrumental")
            case .notFound:
                LyricsMessage(symbol: "text.badge.xmark", text: "No lyrics for this song")
            case .failed:
                VStack(spacing: 8) {
                    LyricsMessage(symbol: "wifi.exclamationmark", text: "Couldn't reach the lyrics service")
                    PillButton(title: "Try Again", symbol: "arrow.clockwise") { lyrics.retry(for: snapshot) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: snapshot.trackIdentity) { lyrics.load(for: snapshot) }
        .animation(.easeInOut(duration: 0.25), value: lyrics.state)
    }

    static var edgeFade: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.14),
                .init(color: .black, location: 0.86),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct SyncedLyricsView: View {
    let lyrics: SyncedLyrics
    let snapshot: NowPlayingSnapshot
    @Environment(NowPlayingService.self) private var nowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let now = snapshot.isPlaying ? context.date : Date()
            // Lead slightly so a line lights up as it's sung, not after.
            let current = lyrics.index(at: snapshot.elapsed(at: now) + 0.3)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(lyrics.lines) { line in
                            LyricRow(line: line, distance: current.map { line.id - $0 } ?? line.id + 1) {
                                guard snapshot.duration > 0 else { return }
                                nowPlaying.seek(toFraction: line.time / snapshot.duration)
                            }
                            .id(line.id)
                        }
                    }
                    .padding(.vertical, 70)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .mask(LyricsPanel.edgeFade)
                .onAppear { proxy.scrollTo(current ?? 0, anchor: .center) }
                .onChange(of: current) { _, line in
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                        proxy.scrollTo(line ?? 0, anchor: .center)
                    }
                }
            }
        }
    }
}

private struct LyricRow: View {
    let line: LyricLine
    /// Lines from the current one: 0 is being sung, negative are past.
    let distance: Int
    let seek: () -> Void
    @State private var hovering = false

    var body: some View {
        let isCurrent = distance == 0
        Text(line.isGap ? "♪" : line.text)
            .font(.notch(16, weight: .bold))
            .foregroundStyle(.white)
            .opacity(isCurrent ? 1 : (hovering ? 0.7 : max(0.22, 0.5 - Double(abs(distance)) * 0.06)))
            .scaleEffect(isCurrent ? 1 : 0.9, anchor: .leading)
            .blur(radius: isCurrent || hovering ? 0 : min(1.2, Double(abs(distance)) * 0.25))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: seek)
            .onHover { hovering = $0 }
            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: isCurrent)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .help("Jump here")
    }
}

private struct LyricsMessage: View {
    let symbol: String
    let text: String
    var busy = false

    var body: some View {
        VStack(spacing: 8) {
            if busy {
                ProgressView().controlSize(.small).tint(.white)
            } else {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.tertiary)
            }
            Text(text).font(.notch(12.5, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
    }
}

struct PlaybackProgress: View {
    let snapshot: NowPlayingSnapshot
    var compact = false
    @Environment(NowPlayingService.self) private var nowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let now = snapshot.isPlaying ? context.date : Date()
            let elapsed = snapshot.elapsed(at: now)
            if compact {
                ScrubBar(progress: snapshot.progress(at: now), tint: .white) { nowPlaying.seek(toFraction: $0) }
                    .disabled(snapshot.duration <= 0)
            } else {
                HStack(spacing: 8) {
                    Text(BrimFormat.clock(elapsed))
                    ScrubBar(progress: snapshot.progress(at: now), tint: .white) { nowPlaying.seek(toFraction: $0) }
                        .disabled(snapshot.duration <= 0)
                    Text(snapshot.duration > 0 ? "-" + BrimFormat.clock(snapshot.duration - elapsed) : "LIVE")
                }
                .font(.notch(10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.tertiary)
            }
        }
    }
}

/// A continuous slider in the notch's style; reports every change while dragging.
struct ValueSlider: View {
    var value: Double
    var tint: Color = .white
    let onChange: (Double) -> Void

    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let height: CGFloat = hovering || dragging ? 6 : 4
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.quaternary)
                Capsule().fill(tint.opacity(0.9)).frame(width: max(height, geometry.size.width * CGFloat(min(1, max(0, value)))))
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        dragging = true
                        onChange(min(1, max(0, drag.location.x / max(1, geometry.size.width))))
                    }
                    .onEnded { _ in dragging = false }
            )
        }
        .frame(height: 14)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hovering || dragging)
    }
}

struct NothingPlayingView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
            Text("Nothing playing")
                .font(.notch(14, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            HStack(spacing: 8) {
                PillButton(title: "Music", symbol: "music.note") { open("com.apple.Music") }
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil {
                    PillButton(title: "Spotify", symbol: "dot.radiowaves.left.and.right") { open("com.spotify.client") }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func open(_ bundle: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
