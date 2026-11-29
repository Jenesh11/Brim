import AppKit
import BrimCore
import Observation
import SwiftUI

/// MediaRemote command numbers, shared by every provider.
enum MediaCommand: Int {
    case play = 0
    case pause = 1
    case togglePlayPause = 2
    case stop = 3
    case nextTrack = 4
    case previousTrack = 5
    case toggleShuffle = 6
    case toggleRepeat = 7
}

/// A source of Now Playing information and transport control.
protocol NowPlayingProvider: AnyObject {
    /// Delivered on the main queue. Artwork data is non-nil only when the artwork changed.
    var onUpdate: ((NowPlayingSnapshot?, Data?) -> Void)? { get set }
    /// The provider can't work on this system; the service falls back to another one.
    var onUnavailable: (() -> Void)? { get set }
    var name: String { get }
    func start()
    func stop()
    func send(_ command: MediaCommand)
    func seek(to seconds: TimeInterval)
}

/// What's playing anywhere on the Mac, with artwork and its accent colour.
@MainActor
@Observable
final class NowPlayingService {
    private(set) var snapshot: NowPlayingSnapshot?
    private(set) var artwork: NSImage?
    private(set) var artworkColor: Color = Theme.accent
    private(set) var sourceAppIcon: NSImage?
    private(set) var sourceAppName: String?
    private(set) var providerName = ""
    /// Bumped on every track change, so views can animate per track.
    private(set) var trackChangeCount = 0

    @ObservationIgnored var onTrackChange: ((NowPlayingSnapshot) -> Void)?
    @ObservationIgnored private var provider: NowPlayingProvider?
    @ObservationIgnored private var artworkHash: String?

    var hasTrack: Bool { snapshot?.hasTrack ?? false }
    var isPlaying: Bool { snapshot?.isPlaying ?? false }
    var title: String { snapshot?.title ?? "" }
    var artist: String { snapshot?.artist ?? "" }

    func start() {
        if let bridge = MediaBridgeProvider.makeIfAvailable() {
            use(bridge)
        } else {
            Log.media.info("Media bridge not bundled; using AppleScript players")
            use(AppleScriptProvider())
        }
    }

    func stop() {
        provider?.stop()
        provider = nil
    }

    /// Demo mode: shows a made-up track with no player behind it.
    func showDemoTrack(_ snapshot: NowPlayingSnapshot, artwork: Data) {
        stop()
        apply(snapshot, artworkData: artwork)
    }

    // MARK: Transport

    func togglePlayPause() {
        if let snapshot { self.snapshot = snapshot.with(isPlaying: !snapshot.isPlaying, at: Date()) }
        provider?.send(.togglePlayPause)
    }

    func nextTrack() { provider?.send(.nextTrack) }
    func previousTrack() { provider?.send(.previousTrack) }
    func toggleShuffle() { provider?.send(.toggleShuffle) }
    func toggleRepeat() { provider?.send(.toggleRepeat) }

    func seek(toFraction fraction: Double) {
        guard let snapshot, snapshot.duration > 0 else { return }
        let seconds = snapshot.duration * min(1, max(0, fraction))
        var updated = snapshot
        updated.elapsedAtTimestamp = seconds
        updated.timestamp = Date()
        self.snapshot = updated
        provider?.seek(to: seconds)
    }

    // MARK: Favorites (Apple Music)

    /// Whether the current Apple Music track is a favourite; nil when unknown or the
    /// player isn't Music.
    private(set) var isFavorite: Bool?
    @ObservationIgnored private let scriptQueue = DispatchQueue(label: "dev.brim.music-favorites", qos: .userInitiated)
    @ObservationIgnored private var favoriteTrack: String?

    var supportsFavorite: Bool { snapshot?.bundleIdentifier == "com.apple.Music" }

    func refreshFavorite() {
        guard supportsFavorite, let identity = snapshot?.trackIdentity, identity != favoriteTrack else { return }
        favoriteTrack = identity
        scriptQueue.async { [weak self] in
            let value = Self.runMusicScript("get favorited of current track") ?? Self.runMusicScript("get loved of current track")
            DispatchQueue.main.async { self?.isFavorite = value?.booleanValue }
        }
    }

    func toggleFavorite() {
        guard supportsFavorite else { return }
        let newValue = !(isFavorite ?? false)
        isFavorite = newValue
        scriptQueue.async {
            if Self.runMusicScript("set favorited of current track to \(newValue)") == nil {
                _ = Self.runMusicScript("set loved of current track to \(newValue)")
            }
        }
    }

    private nonisolated static func runMusicScript(_ command: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: "tell application id \"com.apple.Music\" to \(command)")?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    func openSourceApp() {
        guard let bundle = snapshot?.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
        else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Updates

    private func use(_ newProvider: NowPlayingProvider) {
        provider?.stop()
        provider = newProvider
        providerName = newProvider.name
        newProvider.onUpdate = { [weak self] snapshot, artwork in
            MainActor.assumeIsolated { self?.apply(snapshot, artworkData: artwork) }
        }
        newProvider.onUnavailable = { [weak self] in
            MainActor.assumeIsolated { self?.fallBackToAppleScript() }
        }
        newProvider.start()
    }

    private func fallBackToAppleScript() {
        guard !(provider is AppleScriptProvider) else { return }
        Log.media.notice("Media bridge unavailable; falling back to AppleScript players")
        use(AppleScriptProvider())
    }

    private func apply(_ new: NowPlayingSnapshot?, artworkData: Data?) {
        let old = snapshot
        guard let new else {
            snapshot = nil
            artwork = nil
            artworkHash = nil
            return
        }

        if let artworkData, let image = NSImage(data: artworkData) {
            artwork = image
            artworkHash = new.artworkHash ?? UUID().uuidString
            if let color = image.vividAverageColor() { artworkColor = Color(nsColor: color) }
        } else if new.artworkHash == nil, new.trackIdentity != old?.trackIdentity {
            artwork = nil
            artworkHash = nil
            artworkColor = Theme.accent
        }

        if new.bundleIdentifier != old?.bundleIdentifier {
            if let bundle = new.bundleIdentifier {
                sourceAppIcon = NSWorkspace.shared.appIcon(for: bundle)
                sourceAppName = NSWorkspace.shared.appName(for: bundle)
            } else {
                sourceAppIcon = nil
                sourceAppName = nil
            }
        }

        snapshot = new
        if new.trackIdentity != old?.trackIdentity {
            trackChangeCount += 1
            isFavorite = nil
            // Only announce real changes, not the first track Brim hears about at launch.
            if old != nil { onTrackChange?(new) }
        }
    }
}
