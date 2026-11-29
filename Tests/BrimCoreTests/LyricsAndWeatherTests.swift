import BrimCore
import Foundation
import Testing

@Suite("Synced lyrics")
struct SyncedLyricsTests {
    @Test func parsesTimestampsAndFindsTheCurrentLine() throws {
        let lrc = """
        [ar:Someone]
        [00:12.50] First line
        [00:15.00]Second line
        [00:20.123] Third line
        """
        let lyrics = try #require(SyncedLyrics.parse(lrc: lrc))
        #expect(lyrics.lines.map(\.text) == ["First line", "Second line", "Third line"])
        #expect(lyrics.lines[0].time == 12.5)
        #expect(abs(lyrics.lines[2].time - 20.123) < 0.0001)
        #expect(lyrics.index(at: 5) == nil)
        #expect(lyrics.index(at: 12.5) == 0)
        #expect(lyrics.index(at: 17) == 1)
        #expect(lyrics.index(at: 400) == 2)
    }

    @Test func repeatedTimestampsAndOffsets() throws {
        let lrc = """
        [offset:+500]
        [00:10.00][00:30.00] Chorus
        [00:20.00] Verse
        [00:25.00]
        """
        let lyrics = try #require(SyncedLyrics.parse(lrc: lrc))
        #expect(lyrics.lines.map(\.text) == ["Chorus", "Verse", "", "Chorus"])
        #expect(lyrics.lines[0].time == 9.5)
        #expect(lyrics.lines[2].isGap)
    }

    @Test func plainTextIsNotSynced() {
        #expect(SyncedLyrics.parse(lrc: "Just words\nNo times") == nil)
    }
}

@Suite("Weather")
struct WeatherConditionTests {
    @Test func mapsCodes() {
        #expect(WeatherCondition(code: 0).symbol == "sun.max.fill")
        #expect(WeatherCondition(code: 0, isDay: false).symbol == "moon.stars.fill")
        #expect(WeatherCondition(code: 63).description == "Rain")
        #expect(WeatherCondition(code: 95).symbol == "cloud.bolt.rain.fill")
        #expect(WeatherCondition(code: 1234).description == "Unknown")
    }
}
