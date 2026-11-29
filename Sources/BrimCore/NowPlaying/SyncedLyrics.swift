import Foundation

/// One timed line of lyrics.
public struct LyricLine: Equatable, Sendable, Identifiable {
    public let id: Int
    public let time: TimeInterval
    public let text: String

    public init(id: Int, time: TimeInterval, text: String) {
        self.id = id
        self.time = time
        self.text = text
    }

    /// Instrumental gaps come through as empty lines.
    public var isGap: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
}

/// Time-synced lyrics parsed from the LRC format (`[mm:ss.xx] line`).
public struct SyncedLyrics: Equatable, Sendable {
    public let lines: [LyricLine]

    public init(lines: [LyricLine]) {
        self.lines = lines
    }

    /// Parses LRC text. Handles several timestamps on one line, `[offset:±ms]`, and
    /// ignores metadata tags such as `[ar:…]`. Returns nil when nothing is timed.
    public static func parse(lrc: String) -> SyncedLyrics? {
        var offset: TimeInterval = 0
        var timed: [(TimeInterval, String)] = []
        let stamp = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/

        for rawLine in lrc.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if let match = line.wholeMatch(of: /\s*\[offset:\s*([+-]?\d+)\]\s*/) {
                offset = (Double(String(match.1)) ?? 0) / 1000
                continue
            }
            let matches = line.matches(of: stamp)
            guard !matches.isEmpty, let last = matches.last else { continue }
            let text = String(line[last.range.upperBound...]).trimmingCharacters(in: .whitespaces)
            for match in matches {
                let minutes = Double(String(match.1)) ?? 0
                let seconds = Double(String(match.2)) ?? 0
                var fraction = 0.0
                if let digits = match.3 {
                    let value = Double(String(digits)) ?? 0
                    fraction = value / pow(10, Double(digits.count))
                }
                timed.append((max(0, minutes * 60 + seconds + fraction - offset), text))
            }
        }
        guard !timed.isEmpty else { return nil }
        let sorted = timed.enumerated()
            .sorted { $0.element.0 == $1.element.0 ? $0.offset < $1.offset : $0.element.0 < $1.element.0 }
            .map(\.element)
        return SyncedLyrics(lines: sorted.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) })
    }

    /// Index of the line being sung at `time`, or nil before the first line.
    public func index(at time: TimeInterval) -> Int? {
        guard let first = lines.first, time >= first.time else { return nil }
        var low = 0
        var high = lines.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lines[mid].time <= time { low = mid } else { high = mid - 1 }
        }
        return low
    }
}
