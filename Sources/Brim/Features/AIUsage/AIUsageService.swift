import Foundation
import Observation

/// Token use and an API-price estimate for Claude Code and Codex, read from their local
/// logs (`~/.claude/projects`, `~/.codex/sessions`). Nothing leaves the Mac.
@MainActor
@Observable
final class AIUsageService {
    struct Day: Codable, Equatable, Sendable {
        var input = 0
        var output = 0
        var cacheWrite = 0
        var cacheRead = 0
        var cost = 0.0
        var models: [String: Int] = [:]

        var tokens: Int { input + output + cacheWrite + cacheRead }

        mutating func add(_ other: Day) {
            input += other.input
            output += other.output
            cacheWrite += other.cacheWrite
            cacheRead += other.cacheRead
            cost += other.cost
            for (model, count) in other.models { models[model, default: 0] += count }
        }
    }

    struct Limit: Equatable, Sendable {
        var usedPercent: Double
        var windowMinutes: Int
        var resetsAt: Date?
    }

    private(set) var claude: [String: Day] = [:]
    private(set) var codex: [String: Day] = [:]
    private(set) var codexSession: Limit?
    private(set) var codexWeekly: Limit?
    private(set) var isScanning = false
    private(set) var lastUpdated: Date?
    private(set) var hasClaudeLogs = FileManager.default.fileExists(atPath: UsageScanner.claudeRoot.path)
    private(set) var hasCodexLogs = FileManager.default.fileExists(atPath: UsageScanner.codexRoot.path)

    @ObservationIgnored private let scanner = UsageScanner()
    @ObservationIgnored private var timer: Timer?

    /// Scans now and every minute while the tab is on screen.
    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        Task {
            let result = await scanner.scan()
            claude = result.claude
            codex = result.codex
            codexSession = result.codexSession
            codexWeekly = result.codexWeekly
            hasClaudeLogs = result.hasClaude
            hasCodexLogs = result.hasCodex
            lastUpdated = Date()
            isScanning = false
        }
    }

    // MARK: Derived

    static func key(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// The last `count` days, oldest first, including empty days.
    func days(_ source: [String: Day], last count: Int) -> [(date: Date, day: Day)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<count).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (date, source[Self.key(date)] ?? Day())
        }
    }

    func total(_ source: [String: Day], last count: Int) -> Day {
        days(source, last: count).reduce(into: Day()) { $0.add($1.day) }
    }

    func today(_ source: [String: Day]) -> Day {
        source[Self.key(Date())] ?? Day()
    }

    /// Spend per day over the last week, and that pace over 30 days.
    func forecast(_ source: [String: Day]) -> (perDay: Double, projected: Double, trend: Double) {
        let week = days(source, last: 7)
        let perDay = week.map(\.day.cost).reduce(0, +) / 7
        let previous = days(source, last: 14).prefix(7).map(\.day.cost).reduce(0, +) / 7
        let trend = previous > 0 ? (perDay - previous) / previous : 0
        return (perDay, perDay * 30, trend)
    }

    /// Current run of days with use, and the longest in the last 30.
    func streak(_ source: [String: Day]) -> (current: Int, longest: Int) {
        let history = days(source, last: 30).map { $0.day.tokens > 0 }
        var current = 0
        for active in history.reversed() {
            if active { current += 1 } else if current > 0 || history.last == true { break } else { continue }
        }
        var longest = 0, run = 0
        for active in history {
            run = active ? run + 1 : 0
            longest = max(longest, run)
        }
        return (current, longest)
    }

    static func prettyModel(_ id: String) -> String {
        var name = id.replacingOccurrences(of: "claude-", with: "")
        if let range = name.range(of: #"-\d{8}$"#, options: .regularExpression) { name.removeSubrange(range) }
        let parts = name.split(separator: "-")
        guard let family = parts.first else { return id }
        let version = parts.dropFirst().joined(separator: ".")
        return family.capitalized + (version.isEmpty ? "" : " " + version)
    }
}

// MARK: - Scanner

/// Reads the logs off the main thread. Each file is parsed once; later scans read only
/// what was appended, so a large log history stays cheap to refresh.
actor UsageScanner {
    struct Result: Sendable {
        var claude: [String: AIUsageService.Day]
        var codex: [String: AIUsageService.Day]
        var codexSession: AIUsageService.Limit?
        var codexWeekly: AIUsageService.Limit?
        var hasClaude: Bool
        var hasCodex: Bool
    }

    private struct FileState {
        var size: UInt64 = 0
        var days: [String: AIUsageService.Day] = [:]
        var lastTotal = 0
        var limitsDate: Date?
        var session: AIUsageService.Limit?
        var weekly: AIUsageService.Limit?
    }

    static let claudeRoot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    static let codexRoot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")

    private var claudeFiles: [String: FileState] = [:]
    /// Claude Code repeats a message's usage on every content block, and resumed
    /// sessions copy earlier messages into new files: count each message once.
    private var seenMessages = Set<String>()
    private var codexFiles: [String: FileState] = [:]
    private let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let isoPlain = ISO8601DateFormatter()

    func scan() -> Result {
        let horizon = Date().addingTimeInterval(-32 * 86400)
        let claudePaths = Self.logs(under: Self.claudeRoot, since: horizon)
        let codexPaths = Self.logs(under: Self.codexRoot, since: horizon)

        for (path, size) in claudePaths { update(path: path, size: size, codex: false) }
        for (path, size) in codexPaths { update(path: path, size: size, codex: true) }
        claudeFiles = claudeFiles.filter { claudePaths[$0.key] != nil }
        codexFiles = codexFiles.filter { codexPaths[$0.key] != nil }

        var claude: [String: AIUsageService.Day] = [:]
        for state in claudeFiles.values {
            for (key, day) in state.days { claude[key, default: .init()].add(day) }
        }
        var codex: [String: AIUsageService.Day] = [:]
        var latest: FileState?
        for state in codexFiles.values {
            for (key, day) in state.days { codex[key, default: .init()].add(day) }
            if let date = state.limitsDate, date > (latest?.limitsDate ?? .distantPast) { latest = state }
        }
        return Result(
            claude: claude,
            codex: codex,
            codexSession: latest?.session,
            codexWeekly: latest?.weekly,
            hasClaude: FileManager.default.fileExists(atPath: Self.claudeRoot.path),
            hasCodex: FileManager.default.fileExists(atPath: Self.codexRoot.path)
        )
    }

    private static func logs(under root: URL, since horizon: Date) -> [String: UInt64] {
        var result: [String: UInt64] = [:]
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return result }
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified >= horizon
            else { continue }
            result[url.path] = UInt64(values.fileSize ?? 0)
        }
        return result
    }

    private func update(path: String, size: UInt64, codex: Bool) {
        var state = (codex ? codexFiles[path] : claudeFiles[path]) ?? FileState()
        if size < state.size { state = FileState() }
        guard size > state.size, let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: state.size)
        } catch { return }

        var consumed = state.size
        var carry = Data()
        while true {
            guard let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty else { break }
            var buffer = carry + chunk
            // Only whole lines; keep a trailing partial line for the next chunk or scan.
            guard let lastNewline = buffer.lastIndex(of: 0x0A) else {
                carry = buffer
                continue
            }
            let complete = buffer[buffer.startIndex...lastNewline]
            carry = Data(buffer[buffer.index(after: lastNewline)...])
            consumed += UInt64(complete.count)
            for line in complete.split(separator: 0x0A, omittingEmptySubsequences: true) {
                if codex { parseCodex(line, into: &state) } else { parseClaude(line, into: &state) }
            }
            buffer.removeAll(keepingCapacity: false)
        }
        state.size = consumed
        if codex { codexFiles[path] = state } else { claudeFiles[path] = state }
    }

    private static let usageNeedle = Data("\"usage\"".utf8)
    private static let tokenNeedle = Data("token_count".utf8)

    private func parseClaude(_ line: Data.SubSequence, into state: inout FileState) {
        guard line.range(of: Self.usageNeedle) != nil,
              let json = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let model = message["model"] as? String, model != "<synthetic>",
              let stamp = json["timestamp"] as? String,
              let date = isoFractional.date(from: stamp) ?? isoPlain.date(from: stamp)
        else { return }
        let id = "\(message["id"] as? String ?? UUID().uuidString):\(json["requestId"] as? String ?? "")"
        guard seenMessages.insert(id).inserted else { return }

        let input = usage["input_tokens"] as? Int ?? 0
        let output = usage["output_tokens"] as? Int ?? 0
        let cacheRead = usage["cache_read_input_tokens"] as? Int ?? 0
        let creation = usage["cache_creation_input_tokens"] as? Int ?? 0
        var write5m = creation, write1h = 0
        if let detail = usage["cache_creation"] as? [String: Any] {
            write1h = detail["ephemeral_1h_input_tokens"] as? Int ?? 0
            write5m = detail["ephemeral_5m_input_tokens"] as? Int ?? max(0, creation - write1h)
        }
        let price = ClaudePricing.price(for: model)
        let fast = (usage["speed"] as? String) == "fast" ? ClaudePricing.fastMultiplier(for: model) : 1
        let cost = (Double(input) * price.input
            + Double(output) * price.output
            + Double(write5m) * price.input * 1.25
            + Double(write1h) * price.input * 2
            + Double(cacheRead) * price.cacheRead) / 1_000_000 * fast

        var day = AIUsageService.Day()
        day.input = input
        day.output = output
        day.cacheWrite = creation
        day.cacheRead = cacheRead
        day.cost = cost
        day.models[model] = input + output + creation + cacheRead
        let key = Self.dayKey(date)
        state.days[key, default: .init()].add(day)
    }

    private func parseCodex(_ line: Data.SubSequence, into state: inout FileState) {
        guard line.range(of: Self.tokenNeedle) != nil,
              let json = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
              let payload = json["payload"] as? [String: Any], payload["type"] as? String == "token_count",
              let stamp = json["timestamp"] as? String,
              let date = isoFractional.date(from: stamp) ?? isoPlain.date(from: stamp)
        else { return }
        if let info = payload["info"] as? [String: Any], let total = info["total_token_usage"] as? [String: Any] {
            let totalTokens = total["total_tokens"] as? Int ?? 0
            let delta = max(0, totalTokens - state.lastTotal)
            state.lastTotal = max(state.lastTotal, totalTokens)
            if delta > 0, let last = info["last_token_usage"] as? [String: Any] {
                let cached = last["cached_input_tokens"] as? Int ?? 0
                var day = AIUsageService.Day()
                day.input = max(0, (last["input_tokens"] as? Int ?? 0) - cached)
                day.cacheRead = cached
                day.output = last["output_tokens"] as? Int ?? 0
                // The last-turn counts can lag the running total; trust the total.
                let counted = day.input + day.cacheRead + day.output
                if counted != delta { day.output += delta - counted }
                day.models["codex"] = delta
                state.days[Self.dayKey(date), default: .init()].add(day)
            }
        }
        if let limits = payload["rate_limits"] as? [String: Any] {
            state.limitsDate = date
            state.session = Self.limit(limits["primary"])
            state.weekly = Self.limit(limits["secondary"])
        }
    }

    private static func limit(_ value: Any?) -> AIUsageService.Limit? {
        guard let dict = value as? [String: Any], let used = dict["used_percent"] as? Double else { return nil }
        let resets = (dict["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) }
        return AIUsageService.Limit(usedPercent: used, windowMinutes: dict["window_minutes"] as? Int ?? 0, resetsAt: resets)
    }

    private static func dayKey(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }
}

/// Anthropic's published per-million-token API prices, used for the estimate. Cache
/// writes cost 1.25× input (5-minute) or 2× (1-hour).
enum ClaudePricing {
    struct Price {
        let input: Double
        let output: Double
        let cacheRead: Double
    }

    static func price(for model: String) -> Price {
        let id = model.lowercased()
        let table: [(String, Price)] = [
            ("fable-5-2", Price(input: 8, output: 40, cacheRead: 0.20)),
            ("mythos-5-2", Price(input: 8, output: 40, cacheRead: 0.20)),
            ("fable-5-1", Price(input: 10, output: 50, cacheRead: 0.25)),
            ("mythos-5-1", Price(input: 10, output: 50, cacheRead: 0.25)),
            ("fable-5", Price(input: 10, output: 50, cacheRead: 1.0)),
            ("mythos-5", Price(input: 10, output: 50, cacheRead: 1.0)),
            ("opus-5-5", Price(input: 4, output: 20, cacheRead: 0.20)),
            ("opus-5", Price(input: 5, output: 25, cacheRead: 0.50)),
            ("opus-4-8", Price(input: 5, output: 25, cacheRead: 0.50)),
            ("opus-4-7", Price(input: 5, output: 25, cacheRead: 0.50)),
            ("opus-4-6", Price(input: 5, output: 25, cacheRead: 0.50)),
            ("opus-4-5", Price(input: 5, output: 25, cacheRead: 0.50)),
            ("opus-4", Price(input: 15, output: 75, cacheRead: 1.50)),
            ("sonnet-5-5", Price(input: 2, output: 10, cacheRead: 0.10)),
            ("sonnet-5", Price(input: 2, output: 10, cacheRead: 0.20)),
            ("sonnet-4", Price(input: 3, output: 15, cacheRead: 0.30)),
            ("haiku-5-5", Price(input: 0.10, output: 0.50, cacheRead: 0.01)),
            ("haiku-4-5", Price(input: 1, output: 5, cacheRead: 0.10)),
            ("haiku", Price(input: 0.80, output: 4, cacheRead: 0.08)),
            ("sonnet", Price(input: 3, output: 15, cacheRead: 0.30)),
            ("opus", Price(input: 5, output: 25, cacheRead: 0.50)),
            ("fable", Price(input: 8, output: 40, cacheRead: 0.20)),
        ]
        return table.first { id.contains($0.0) }?.1 ?? Price(input: 4, output: 20, cacheRead: 0.20)
    }

    /// Fast mode bills at a premium on the models that offer it.
    static func fastMultiplier(for model: String) -> Double {
        let id = model.lowercased()
        if id.contains("opus-5-5") || id.contains("fable-5-2") || id.contains("mythos-5-2") { return 2 }
        if id.contains("opus-5") || id.contains("opus-4-8") { return 2 }
        return 1
    }
}
