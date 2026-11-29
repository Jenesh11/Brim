import BrimCore
import SwiftUI

/// The notch on the lock screen: a lock on the left of the camera and, if chosen, the
/// battery on the right. On unlock the lock springs open and the pill folds away.
struct LockPillView: View {
    @Environment(LockScreenPresentation.self) private var presentation
    @Environment(BatteryService.self) private var battery
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let notch = presentation.metrics.notchSize
        let side: CGFloat = presentation.isShown ? (presentation.isUnlocking ? 40 : 52) : 0

        HStack(spacing: 0) {
            Image(systemName: presentation.isUnlocking ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace.downUp))
                .symbolEffect(.bounce, value: presentation.isUnlocking)
                .frame(width: side, alignment: .center)
                .opacity(presentation.isShown ? 1 : 0)
            Spacer(minLength: notch.width)
            Group {
                if settings.lockScreenBattery, battery.hasBattery, !presentation.isUnlocking {
                    HStack(spacing: 3) {
                        if battery.isCharging {
                            Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.green)
                        }
                        Text("\(battery.level)%")
                            .font(.notch(12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(battery.level <= 20 && !battery.isCharging ? Theme.red : .white)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .frame(width: side, alignment: .center)
            .opacity(presentation.isShown ? 1 : 0)
        }
        .frame(width: notch.width + side * 2, height: notch.height)
        .padding(.horizontal, 6)
        .background(Color.black)
        .clipShape(NotchShape(topRadius: 6, bottomRadius: min(14, notch.height * 0.4)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(presentation.metrics.hasNotch || presentation.isShown ? 1 : 0)
    }
}

/// The lock-screen widgets under the system clock: Now Playing while music plays, and
/// the battery. Each is a pane of glass over the album-art wallpaper.
struct LockCardsView: View {
    @Environment(LockScreenPresentation.self) private var presentation
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(BatteryService.self) private var battery
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let showing = presentation.isShown && !presentation.isUnlocking
        VStack(spacing: 10) {
            if showing, settings.lockScreenMusic, let snapshot = nowPlaying.snapshot, snapshot.hasTrack {
                LockMusicCard(snapshot: snapshot)
                    .transition(.modifier(
                        active: SoftAppear(offset: CGSize(width: 0, height: 18), scale: 0.92, blur: 10, opacity: 0),
                        identity: SoftAppear()
                    ))
            }
            if showing, settings.lockBatteryCard, battery.hasBattery {
                LockBatteryCard()
                    .transition(.modifier(
                        active: SoftAppear(offset: CGSize(width: 0, height: 18), scale: 0.92, blur: 10, opacity: 0),
                        identity: SoftAppear()
                    ))
            }
        }
        .frame(width: LockCardsView.cardWidth)
        .scaleEffect(settings.lockCardScale, anchor: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 20)
        .animation(Motion.animation(.open, settings), value: showing)
        .animation(Motion.animation(.content, settings), value: nowPlaying.hasTrack)
        .environment(\.colorScheme, .dark)
    }

    static let cardWidth: CGFloat = 340
}

private struct LockMusicCard: View {
    let snapshot: NowPlayingSnapshot
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(LyricsService.self) private var lyrics
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 11) {
                ArtworkView(image: nowPlaying.artwork, size: 54, cornerRadius: 11, glow: nil, isPlaying: snapshot.isPlaying)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: snapshot.title, font: .notch(14, weight: .bold), height: 18)
                    MarqueeText(text: snapshot.artist, font: .notch(11.5, weight: .medium), color: .white.opacity(0.75), height: 15)
                }
                Spacer(minLength: 0)
            }
            LockProgress(snapshot: snapshot)
            HStack(spacing: 0) {
                LockControl(symbol: "shuffle", size: 11, isActive: snapshot.shuffleEnabled == true) { nowPlaying.toggleShuffle() }
                Spacer()
                LockControl(symbol: "backward.fill", size: 15) { nowPlaying.previousTrack() }
                Spacer()
                Button { nowPlaying.togglePlayPause() } label: {
                    Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace.downUp))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.22)))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle(pressedScale: 0.85))
                Spacer()
                LockControl(symbol: "forward.fill", size: 15) { nowPlaying.nextTrack() }
                Spacer()
                LockControl(
                    symbol: snapshot.repeatMode == .one ? "repeat.1" : "repeat",
                    size: 11,
                    isActive: snapshot.repeatMode == .all || snapshot.repeatMode == .one
                ) { nowPlaying.toggleRepeat() }
            }
            .padding(.horizontal, 6)
            if settings.lockShowLyrics, case .synced(let synced) = lyrics.state {
                LockLyricLine(lyrics: synced, snapshot: snapshot)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .lockGlass(cornerRadius: 22)
        .task(id: snapshot.trackIdentity) {
            if settings.lockShowLyrics { lyrics.load(for: snapshot) }
        }
    }
}

private struct LockControl: View {
    let symbol: String
    let size: CGFloat
    var isActive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(isActive ? .white : .white.opacity(0.75))
                .frame(width: 30, height: 30)
                .background(Circle().fill(isActive ? Color.white.opacity(0.18) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.82))
    }
}

/// A thin progress line with elapsed and remaining time, like the system's.
private struct LockProgress: View {
    let snapshot: NowPlayingSnapshot
    @Environment(NowPlayingService.self) private var nowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let now = snapshot.isPlaying ? context.date : Date()
            let elapsed = snapshot.elapsed(at: now)
            VStack(spacing: 3) {
                ScrubBar(progress: snapshot.progress(at: now), tint: .white) { nowPlaying.seek(toFraction: $0) }
                    .frame(height: 10)
                    .disabled(snapshot.duration <= 0)
                HStack {
                    Text(BrimFormat.clock(elapsed))
                    Spacer()
                    Text(snapshot.duration > 0 ? "-" + BrimFormat.clock(max(0, snapshot.duration - elapsed)) : "")
                }
                .font(.notch(9.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
            }
        }
    }
}

private struct LockBatteryCard: View {
    @Environment(BatteryService.self) private var battery

    var body: some View {
        let tint: Color = battery.isCharging ? Theme.green : (battery.level <= 20 ? Theme.red : Color(red: 0.2, green: 0.6, blue: 1))
        HStack(spacing: 10) {
            BatteryGlyph(level: battery.level, tint: tint, isCharging: battery.isCharging)
            VStack(spacing: 5) {
                HStack {
                    Text(battery.isCharging ? "Charging" : "Battery")
                        .font(.notch(11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text("\(battery.level)%")
                        .font(.notch(11.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(value: Double(battery.level)))
                }
                LevelBar(value: Double(battery.level) / 100, tint: tint, height: 5)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .lockGlass(cornerRadius: 18)
    }
}

private struct BatteryGlyph: View {
    let level: Int
    let tint: Color
    let isCharging: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.2)
                .frame(width: 30, height: 15)
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(tint)
                .frame(width: max(3, 26 * CGFloat(level) / 100), height: 11)
                .padding(.leading, 2)
            if isCharging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30)
            }
        }
        .overlay(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.55)).frame(width: 2, height: 5).offset(x: 3)
        }
    }
}

/// The lyric being sung, under the controls.
private struct LockLyricLine: View {
    let lyrics: SyncedLyrics
    let snapshot: NowPlayingSnapshot

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.3)) { context in
            let now = snapshot.isPlaying ? context.date : Date()
            let index = lyrics.index(at: snapshot.elapsed(at: now) + 0.3)
            let text = index.flatMap { lyrics.lines.indices.contains($0) ? lyrics.lines[$0].text : nil } ?? ""
            Text(text.isEmpty ? "♪" : text)
                .font(.notch(13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .id(text)
                .transition(.modifier(active: SoftAppear(offset: CGSize(width: 0, height: 6), blur: 5, opacity: 0), identity: SoftAppear()))
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: text)
        }
    }
}

// MARK: - Glass

/// A pane of frosted glass over the lock screen: a blurred crop of the exact wallpaper
/// behind it, with Liquid Glass on top on macOS 26, a light tint and a rim of light.
private struct LockGlass: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(AppSettings.self) private var settings

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if settings.lockGlassCard {
            content
                .liquidGlass(in: shape, clear: true)
                .background {
                    ZStack {
                        ScreenBackdrop()
                        Color.white.opacity(0.1)
                    }
                    .clipShape(shape)
                }
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
        } else {
            content
                .background(shape.fill(Color.black.opacity(0.62)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.1)))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        }
    }
}

private extension View {
    func lockGlass(cornerRadius: CGFloat) -> some View {
        modifier(LockGlass(cornerRadius: cornerRadius))
    }
}

/// The part of the lock-screen wallpaper directly behind this view, blurred — so glass
/// over it looks like it's really refracting the album art underneath.
private struct ScreenBackdrop: View {
    @Environment(LockScreenPresentation.self) private var presentation
    @Environment(LockWallpaper.self) private var wallpaper
    @Environment(NowPlayingService.self) private var nowPlaying

    var body: some View {
        GeometryReader { proxy in
            let local = proxy.frame(in: .global)
            let screen = presentation.screenFrame
            let window = presentation.windowFrame
            if let image = wallpaper.image, screen.width > 0 {
                // This view's top-left corner, in screen coordinates measured from the top.
                let x = window.minX - screen.minX + local.minX
                let y = screen.maxY - window.maxY + local.minY
                Image(nsImage: image)
                    .resizable()
                    .frame(width: screen.width, height: screen.height)
                    .offset(x: -x, y: -y)
                    .blur(radius: 24)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    .clipped()
            } else if let artwork = nowPlaying.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 30)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .overlay(Color.black.opacity(0.25))
            } else {
                Color.black.opacity(0.45)
            }
        }
    }
}
