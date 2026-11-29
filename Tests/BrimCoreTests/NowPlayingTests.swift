import BrimCore
import Foundation
import Testing

@Suite("Now Playing")
struct NowPlayingTests {
    @Test func elapsedTimeAdvancesOnlyWhilePlaying() {
        let start = Date(timeIntervalSince1970: 1_000)
        let playing = NowPlayingSnapshot(title: "Song", duration: 200, elapsedAtTimestamp: 50, timestamp: start, playbackRate: 1, isPlaying: true)
        #expect(playing.elapsed(at: start.addingTimeInterval(10)) == 60)
        #expect(playing.elapsed(at: start.addingTimeInterval(1_000)) == 200)

        let paused = playing.with(isPlaying: false, at: start.addingTimeInterval(10))
        #expect(paused.elapsed(at: start.addingTimeInterval(100)) == 60)
        #expect(paused.trackIdentity == playing.trackIdentity)
    }

    @Test func decodesABridgeLine() throws {
        let line = #"{"type":"nowPlaying","isPlaying":true,"title":"Teardrop","artist":"Massive Attack","album":"Mezzanine","duration":330.5,"elapsed":12,"rate":1,"timestamp":1700000000,"artworkHash":"abc","bundleIdentifier":"com.apple.Music","shuffleMode":3,"repeatMode":2}"#
        let message = try #require(MediaBridgeMessage.decode(line: Data(line.utf8)))
        let snapshot = try #require(message.snapshot)
        #expect(snapshot.title == "Teardrop")
        #expect(snapshot.isPlaying)
        #expect(snapshot.duration == 330.5)
        #expect(snapshot.bundleIdentifier == "com.apple.Music")
        #expect(snapshot.shuffleEnabled == true)
        #expect(snapshot.repeatMode == .one)
        #expect(snapshot.timestamp == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func emptyAndTitlelessMessagesMeanNothingIsPlaying() throws {
        let empty = try #require(MediaBridgeMessage.decode(line: Data(#"{"type":"nowPlaying","empty":true}"#.utf8)))
        #expect(empty.snapshot == nil)
        let blank = try #require(MediaBridgeMessage.decode(line: Data(#"{"type":"nowPlaying","isPlaying":false}"#.utf8)))
        #expect(blank.snapshot == nil)
        #expect(MediaBridgeMessage.decode(line: Data("not json".utf8)) == nil)
    }
}
