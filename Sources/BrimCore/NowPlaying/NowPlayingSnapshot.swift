import Foundation

/// What's playing, as last reported by the system (or a player app).
public struct NowPlayingSnapshot: Equatable, Sendable {
    public enum RepeatMode: Int, Sendable {
        case off = 1
        case one = 2
        case all = 3
    }

    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    /// Playback position at `timestamp`.
    public var elapsedAtTimestamp: TimeInterval
    public var timestamp: Date
    public var playbackRate: Double
    public var isPlaying: Bool
    public var bundleIdentifier: String?
    public var artworkHash: String?
    public var shuffleEnabled: Bool?
    public var repeatMode: RepeatMode?

    public init(
        title: String,
        artist: String = "",
        album: String = "",
        duration: TimeInterval = 0,
        elapsedAtTimestamp: TimeInterval = 0,
        timestamp: Date = Date(),
        playbackRate: Double = 1,
        isPlaying: Bool = false,
        bundleIdentifier: String? = nil,
        artworkHash: String? = nil,
        shuffleEnabled: Bool? = nil,
        repeatMode: RepeatMode? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsedAtTimestamp = elapsedAtTimestamp
        self.timestamp = timestamp
        self.playbackRate = playbackRate
        self.isPlaying = isPlaying
        self.bundleIdentifier = bundleIdentifier
        self.artworkHash = artworkHash
        self.shuffleEnabled = shuffleEnabled
        self.repeatMode = repeatMode
    }

    public var hasTrack: Bool { !title.isEmpty || !artist.isEmpty }

    /// Identifies the track regardless of playback position or play state.
    public var trackIdentity: String { "\(title)\u{1F}\(artist)\u{1F}\(album)" }

    /// Position extrapolated to `now` while playing.
    public func elapsed(at now: Date) -> TimeInterval {
        var value = elapsedAtTimestamp
        if isPlaying {
            let rate = playbackRate > 0 ? playbackRate : 1
            value += max(0, now.timeIntervalSince(timestamp)) * rate
        }
        if duration > 0 { value = min(value, duration) }
        return max(0, value)
    }

    public func progress(at now: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, elapsed(at: now) / duration)
    }

    /// The same track with play state and position changed, e.g. for optimistic UI updates.
    public func with(isPlaying: Bool, at now: Date) -> NowPlayingSnapshot {
        var copy = self
        copy.elapsedAtTimestamp = elapsed(at: now)
        copy.timestamp = now
        copy.isPlaying = isPlaying
        return copy
    }
}

/// One line of JSON written by the media bridge helper (see `Bridge/`).
public struct MediaBridgeMessage: Decodable, Sendable {
    public var type: String
    public var message: String?
    public var empty: Bool?
    public var isPlaying: Bool?
    public var title: String?
    public var artist: String?
    public var album: String?
    public var duration: Double?
    public var elapsed: Double?
    public var rate: Double?
    public var timestamp: Double?
    /// Base64 artwork, only sent when it differs from the previous message's.
    public var artwork: String?
    public var artworkHash: String?
    public var bundleIdentifier: String?
    public var shuffleMode: Int?
    public var repeatMode: Int?

    public static func decode(line: Data) -> MediaBridgeMessage? {
        try? JSONDecoder().decode(MediaBridgeMessage.self, from: line)
    }

    /// The snapshot this message describes, or nil when nothing is playing.
    public var snapshot: NowPlayingSnapshot? {
        guard type == "nowPlaying", empty != true else { return nil }
        let playing = isPlaying ?? ((rate ?? 0) > 0)
        let snapshot = NowPlayingSnapshot(
            title: title ?? "",
            artist: artist ?? "",
            album: album ?? "",
            duration: max(0, duration ?? 0),
            elapsedAtTimestamp: max(0, elapsed ?? 0),
            timestamp: timestamp.map { Date(timeIntervalSince1970: $0) } ?? Date(),
            playbackRate: rate ?? (playing ? 1 : 0),
            isPlaying: playing,
            bundleIdentifier: bundleIdentifier,
            artworkHash: artworkHash,
            shuffleEnabled: shuffleMode.flatMap { $0 == 0 ? nil : $0 > 1 },
            repeatMode: repeatMode.flatMap(NowPlayingSnapshot.RepeatMode.init(rawValue:))
        )
        return snapshot.hasTrack ? snapshot : nil
    }
}
