import BrimCore
import SwiftUI

/// What hovering the notch shows while music plays: artwork, title, a scrubber and
/// transport, without opening the full panel. Click anywhere else in it to open.
struct MiniPlayerView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NotchModel.self) private var model
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(AppSettings.self) private var settings
    @Environment(\.notchNamespace) private var namespace

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
                .frame(height: max(0, model.metrics.notchSize.height - 6))
            if let snapshot = nowPlaying.snapshot, snapshot.hasTrack {
                VStack(spacing: 9) {
                    HStack(spacing: 11) {
                        ArtworkView(image: nowPlaying.artwork, size: 42, cornerRadius: 10, glow: nil, isPlaying: snapshot.isPlaying)
                            .matchedInNotch("artwork", in: namespace)
                        VStack(alignment: .leading, spacing: 1) {
                            MarqueeText(text: snapshot.title, font: .notch(13.5, weight: .bold), height: 17)
                            MarqueeText(text: snapshot.artist, font: .notch(11.5, weight: .medium), color: Theme.secondary, height: 15)
                        }
                        AudioBars(isPlaying: snapshot.isPlaying, tint: settings.tintWithArtwork ? nowPlaying.artworkColor : .white, maxHeight: 14)
                            .padding(.trailing, 2)
                    }
                    HStack(spacing: 8) {
                        TimelineView(.periodic(from: .now, by: 0.5)) { context in
                            let now = snapshot.isPlaying ? context.date : Date()
                            HStack(spacing: 8) {
                                Text(BrimFormat.clock(snapshot.elapsed(at: now)))
                                ScrubBar(progress: snapshot.progress(at: now)) { nowPlaying.seek(toFraction: $0) }
                                Text(snapshot.duration > 0 ? "-" + BrimFormat.clock(snapshot.duration - snapshot.elapsed(at: now)) : "LIVE")
                            }
                            .font(.notch(10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.tertiary)
                        }
                    }
                    HStack(spacing: 0) {
                        NotchMenuButton(makeMenu: { NotchMenus.track(env) }) {
                            HeaderGlyph(symbol: "ellipsis", size: 12)
                                .background(Circle().fill(Theme.control))
                        }
                        Spacer()
                        TransportButton(symbol: "backward.fill", size: 15, diameter: 34) { nowPlaying.previousTrack() }
                        TransportButton(symbol: snapshot.isPlaying ? "pause.fill" : "play.fill", size: 22, diameter: 40) { nowPlaying.togglePlayPause() }
                        TransportButton(symbol: "forward.fill", size: 15, diameter: 34) { nowPlaying.nextTrack() }
                        Spacer()
                        NotchMenuButton(makeMenu: { NotchMenus.outputs(env) }) {
                            HeaderGlyph(symbol: env.audio.outputDevices.first(where: \.isDefault)?.symbol ?? "airplayaudio", size: 12)
                        }
                        .help("Output: \(env.audio.outputDeviceName)")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.open() }
        .onChange(of: nowPlaying.hasTrack) { _, hasTrack in
            if !hasTrack { model.close() }
        }
    }
}
