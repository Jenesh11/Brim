import BrimCore
import CryptoKit
import Foundation
import Observation

/// Synced lyrics from LRCLIB (lrclib.net), a free, open lyrics database with no account
/// or API key. Lyrics are fetched only when a lyrics view is on screen and the setting
/// is on, then cached on disk so a song is only ever looked up once.
@MainActor
@Observable
final class LyricsService {
    enum State: Equatable {
        case idle
        case loading
        case synced(SyncedLyrics)
        case plain(String)
        case instrumental
        case notFound
        case failed
    }

    private(set) var state: State = .idle
    private(set) var trackIdentity: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var memory: [String: State] = [:]
    @ObservationIgnored private let cacheFolder: URL = {
        let url = AppInfo.supportDirectory.appendingPathComponent("Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private struct Record: Codable {
        var syncedLyrics: String?
        var plainLyrics: String?
        var instrumental: Bool?
        var duration: Double?
    }

    /// Loads lyrics for the snapshot's track if they aren't loaded already.
    func load(for snapshot: NowPlayingSnapshot) {
        let identity = snapshot.trackIdentity
        guard identity != trackIdentity || state == .failed else { return }
        trackIdentity = identity
        task?.cancel()

        if let cached = memory[identity] ?? readDisk(identity) {
            memory[identity] = cached
            state = cached
            return
        }
        state = .loading
        task = Task { [weak self] in
            let result = await Self.fetch(snapshot)
            guard let self, !Task.isCancelled, self.trackIdentity == identity else { return }
            let state = Self.state(from: result)
            self.state = state
            if state != .failed {
                self.memory[identity] = state
                self.writeDisk(identity, result)
            }
        }
    }

    func retry(for snapshot: NowPlayingSnapshot) {
        memory[snapshot.trackIdentity] = nil
        try? FileManager.default.removeItem(at: cacheURL(snapshot.trackIdentity))
        trackIdentity = nil
        load(for: snapshot)
    }

    // MARK: Network

    private enum FetchError: Error {
        case notFound
        case network
    }

    /// The best LRCLIB record for the track; `.notFound` when there isn't one.
    private nonisolated static func fetch(_ snapshot: NowPlayingSnapshot) async -> Result<Record, FetchError> {
        // Exact match first (title, artist, album, duration), then a fuzzy search.
        var exact = URLComponents(string: "https://lrclib.net/api/get")!
        exact.queryItems = [
            URLQueryItem(name: "track_name", value: snapshot.title),
            URLQueryItem(name: "artist_name", value: snapshot.artist),
            URLQueryItem(name: "album_name", value: snapshot.album),
            URLQueryItem(name: "duration", value: String(Int(snapshot.duration.rounded()))),
        ]
        let exactResult = await request(exact.url!, as: Record.self)
        if case .success = exactResult { return exactResult }
        if case .failure(.network) = exactResult { return exactResult }

        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [
            URLQueryItem(name: "track_name", value: snapshot.title),
            URLQueryItem(name: "artist_name", value: snapshot.artist),
        ]
        switch await request(search.url!, as: [Record].self) {
        case .success(let records):
            // Prefer synced lyrics whose duration is close to the track's.
            let ranked = records.sorted { lhs, rhs in
                let lhsSynced = lhs.syncedLyrics != nil, rhsSynced = rhs.syncedLyrics != nil
                if lhsSynced != rhsSynced { return lhsSynced }
                return abs((lhs.duration ?? 0) - snapshot.duration) < abs((rhs.duration ?? 0) - snapshot.duration)
            }
            guard let best = ranked.first else { return .failure(.notFound) }
            return .success(best)
        case .failure(let error):
            return .failure(error)
        }
    }

    private nonisolated static func request<T: Decodable>(_ url: URL, as type: T.Type) async -> Result<T, FetchError> {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Brim (open-source macOS notch app)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { return .failure(.notFound) }
            guard status == 200 else { return .failure(.network) }
            guard let value = try? JSONDecoder().decode(T.self, from: data) else { return .failure(.notFound) }
            return .success(value)
        } catch {
            return .failure(.network)
        }
    }

    private static func state(from result: Result<Record, FetchError>) -> State {
        switch result {
        case .failure(.network): return .failed
        case .failure(.notFound): return .notFound
        case .success(let record): return state(from: record)
        }
    }

    private static func state(from record: Record) -> State {
        if record.instrumental == true { return .instrumental }
        if let synced = record.syncedLyrics, let parsed = SyncedLyrics.parse(lrc: synced) { return .synced(parsed) }
        if let plain = record.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .plain(plain) }
        return .notFound
    }

    // MARK: Disk cache

    private func cacheURL(_ identity: String) -> URL {
        let name = SHA256.hash(data: Data(identity.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return cacheFolder.appendingPathComponent("\(name).json")
    }

    private func readDisk(_ identity: String) -> State? {
        guard let data = try? Data(contentsOf: cacheURL(identity)),
              let record = try? JSONDecoder().decode(Record.self, from: data)
        else { return nil }
        return Self.state(from: record)
    }

    /// Not-found results are cached too (as an empty record) so a song isn't looked up
    /// again on every play.
    private func writeDisk(_ identity: String, _ result: Result<Record, FetchError>) {
        let record: Record
        switch result {
        case .success(let found): record = found
        case .failure(.notFound): record = Record()
        case .failure(.network): return
        }
        guard let data = try? JSONEncoder().encode(record) else { return }
        try? data.write(to: cacheURL(identity), options: .atomic)
    }
}
