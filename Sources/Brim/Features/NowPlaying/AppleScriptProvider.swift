import AppKit
import BrimCore
import Foundation

/// Fallback Now Playing source that asks Music and Spotify directly over Apple Events.
/// Polls every 1.5 s, and only while one of them is running.
final class AppleScriptProvider: NowPlayingProvider {
    var onUpdate: ((NowPlayingSnapshot?, Data?) -> Void)?
    var onUnavailable: (() -> Void)?
    let name = "Music & Spotify"

    private enum Player: String, CaseIterable {
        case spotify = "com.spotify.client"
        case music = "com.apple.Music"
    }

    private let queue = DispatchQueue(label: "dev.brim.applescript-media", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var activePlayer: Player?
    private var lastIdentity: String?
    private var reportedEmpty = false

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(1500), leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func send(_ command: MediaCommand) {
        queue.async { [weak self] in
            guard let self, let player = self.activePlayer else { return }
            let verb: String
            switch command {
            case .play: verb = "play"
            case .pause: verb = "pause"
            case .togglePlayPause: verb = "playpause"
            case .stop: verb = "pause"
            case .nextTrack: verb = "next track"
            case .previousTrack: verb = "previous track"
            case .toggleShuffle:
                verb = player == .music ? "set shuffle enabled to not shuffle enabled" : "set shuffling to not shuffling"
            case .toggleRepeat:
                verb = player == .music ? "set song repeat to (if song repeat is off then all else off)" : "set repeating to not repeating"
            }
            self.run("tell application id \"\(player.rawValue)\" to \(verb)")
            self.poll()
        }
    }

    func seek(to seconds: TimeInterval) {
        queue.async { [weak self] in
            guard let self, let player = self.activePlayer else { return }
            self.run("tell application id \"\(player.rawValue)\" to set player position to \(seconds)")
            self.poll()
        }
    }

    // MARK: Polling (on `queue`)

    private func poll() {
        let running = Player.allCases.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty }
        var best: (Player, NowPlayingSnapshot, String?)?
        for player in running {
            guard let (snapshot, artworkURL) = query(player) else { continue }
            if best == nil || (snapshot.isPlaying && best?.1.isPlaying == false) {
                best = (player, snapshot, artworkURL)
            }
        }

        guard let (player, snapshot, artworkURL) = best else {
            activePlayer = nil
            lastIdentity = nil
            if !reportedEmpty {
                reportedEmpty = true
                deliver(nil, nil)
            }
            return
        }
        reportedEmpty = false
        activePlayer = player

        var artwork: Data?
        let trackChanged = snapshot.trackIdentity != lastIdentity
        if trackChanged {
            lastIdentity = snapshot.trackIdentity
            artwork = fetchArtwork(player, url: artworkURL)
        }
        var reported = snapshot
        // A non-nil hash tells the service to keep the artwork it already has.
        reported.artworkHash = trackChanged ? artwork.map { ContentHasher.hash($0) } : "unchanged"
        deliver(reported, artwork)
    }

    private func deliver(_ snapshot: NowPlayingSnapshot?, _ artwork: Data?) {
        DispatchQueue.main.async { [weak self] in self?.onUpdate?(snapshot, artwork) }
    }

    private func query(_ player: Player) -> (NowPlayingSnapshot, String?)? {
        let script: String
        switch player {
        case .music:
            script = """
            tell application id "com.apple.Music"
                if player state is stopped then return {"stopped"}
                set t to current track
                return {player state as string, name of t, artist of t, album of t, duration of t, player position, shuffle enabled, ""}
            end tell
            """
        case .spotify:
            script = """
            tell application id "com.spotify.client"
                if player state is stopped then return {"stopped"}
                set t to current track
                return {player state as string, name of t, artist of t, album of t, (duration of t) / 1000, player position, shuffling, artwork url of t}
            end tell
            """
        }
        guard let result = run(script), result.numberOfItems >= 7,
              result.atIndex(1)?.stringValue != "stopped"
        else { return nil }

        let state = result.atIndex(1)?.stringValue ?? ""
        let snapshot = NowPlayingSnapshot(
            title: result.atIndex(2)?.stringValue ?? "",
            artist: result.atIndex(3)?.stringValue ?? "",
            album: result.atIndex(4)?.stringValue ?? "",
            duration: result.atIndex(5)?.doubleValue ?? 0,
            elapsedAtTimestamp: result.atIndex(6)?.doubleValue ?? 0,
            timestamp: Date(),
            playbackRate: state == "playing" ? 1 : 0,
            isPlaying: state == "playing",
            bundleIdentifier: player.rawValue,
            shuffleEnabled: result.atIndex(7)?.booleanValue
        )
        guard snapshot.hasTrack else { return nil }
        return (snapshot, result.numberOfItems >= 8 ? result.atIndex(8)?.stringValue : nil)
    }

    private func fetchArtwork(_ player: Player, url: String?) -> Data? {
        switch player {
        case .music:
            return run("tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track")?.data
        case .spotify:
            guard let url, let artworkURL = URL(string: url), artworkURL.scheme == "https" else { return nil }
            return try? Data(contentsOf: artworkURL)
        }
    }

    @discardableResult
    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
