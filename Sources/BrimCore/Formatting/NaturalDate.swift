import Foundation

/// Pulls a date out of a line like "Lunch with Sam tomorrow 1pm", returning the
/// remaining title, the date, and whether a time of day was given.
public enum NaturalDate {
    public struct Parsed: Equatable, Sendable {
        public var title: String
        public var date: Date?
        public var hasTime: Bool
    }

    private static let timeWords = ["am", "pm", ":", "noon", "midnight", "morning", "evening", "tonight", "afternoon", "o'clock"]

    public static func parse(_ text: String, now: Date = Date()) -> Parsed {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        else { return Parsed(title: trimmed, date: nil, hasTime: false) }

        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let match = detector.firstMatch(in: trimmed, options: [], range: range),
              let date = match.date,
              let matchRange = Range(match.range, in: trimmed)
        else { return Parsed(title: trimmed, date: nil, hasTime: false) }

        let phrase = trimmed[matchRange].lowercased()
        let hasTime = timeWords.contains { phrase.contains($0) } || phrase.range(of: #"\b\d{1,2}\s?(h|hr|hrs)\b"#, options: .regularExpression) != nil
        var title = trimmed
        title.removeSubrange(matchRange)
        // Tidy connecting words left behind ("Dentist on" → "Dentist").
        title = title
            .replacingOccurrences(of: #"\s+(on|at|by|for|due)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if title.isEmpty { title = trimmed }

        var resolved = date
        if !hasTime {
            resolved = Calendar.current.startOfDay(for: date)
        }
        return Parsed(title: title, date: resolved, hasTime: hasTime)
    }

    /// Splits off an "@Name" token, used to choose a calendar or list.
    public static func extractTag(_ text: String) -> (text: String, tag: String?) {
        guard let range = text.range(of: #"(^|\s)@([\p{L}\p{N}_-]+)"#, options: .regularExpression) else { return (text, nil) }
        let token = text[range].trimmingCharacters(in: .whitespaces)
        var rest = text
        rest.removeSubrange(range)
        return (rest.trimmingCharacters(in: .whitespaces), String(token.dropFirst()))
    }
}
