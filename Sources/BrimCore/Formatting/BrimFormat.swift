import Foundation

/// Formatting shared by the notch views. Pure and locale-light so it's easy to test.
public enum BrimFormat {
    /// `0:05`, `12:34` or `1:02:03`. Countdowns round up so they never show 0:00 early.
    public static func clock(_ seconds: TimeInterval, roundingUp: Bool = false) -> String {
        let value = max(0, seconds)
        let whole = Int(roundingUp ? value.rounded(.up) : value.rounded(.down))
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let secs = whole % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// `45s`, `25m`, `1h 5m`.
    public static func compactDuration(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded()))
        if whole < 60 { return "\(whole)s" }
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        if hours == 0 { return "\(minutes)m" }
        return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
    }

    /// `now`, `5m`, `3h`, `2d`, then a short date.
    public static func age(of date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<45: return "now"
        case ..<3600: return "\(Int(seconds / 60).clamped(min: 1))m"
        case ..<86_400: return "\(Int(seconds / 3600))h"
        case ..<604_800: return "\(Int(seconds / 86_400))d"
        default:
            let formatter = DateFormatter()
            formatter.setLocalizedDateFormatFromTemplate("MMMd")
            return formatter.string(from: date)
        }
    }

    /// `512 KB/s`, `3.4 MB/s`.
    public static func throughput(_ bytesPerSecond: Double) -> String {
        bytes(UInt64(max(0, bytesPerSecond))) + "/s"
    }

    public static func bytes(_ count: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.zeroPadsFractionDigits = false
        return formatter.string(fromByteCount: Int64(clamping: count))
    }

    /// `42%` from a 0–1 fraction.
    public static func percent(_ fraction: Double) -> String {
        "\(Int((min(1, max(0, fraction)) * 100).rounded()))%"
    }
}

extension Int {
    func clamped(min lower: Int) -> Int { Swift.max(lower, self) }
}
