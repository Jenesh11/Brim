import BrimCore
import SwiftUI

/// Claude Code and Codex at a glance: today, the last 30 days, a spend forecast, daily
/// bars, the model mix and your streak.
struct AIUsageView: View {
    enum Page: String, Hashable { case overview, claude, codex }

    @Environment(AIUsageService.self) private var usage
    @Environment(AppSettings.self) private var settings
    @State private var page: Page = .overview

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                NotchChips(options: [(Page.overview, "Overview"), (.claude, "Claude"), (.codex, "Codex")], selection: $page)
                Spacer()
                if let updated = usage.lastUpdated {
                    Text("Updated \(BrimFormat.age(of: updated))")
                        .font(.notch(10))
                        .foregroundStyle(Theme.tertiary)
                }
                IconButton(symbol: "arrow.clockwise", size: 11, diameter: 24, help: "Refresh") { usage.refresh() }
                    .rotationEffect(.degrees(usage.isScanning ? 360 : 0))
                    .animation(usage.isScanning ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: usage.isScanning)
            }
            if usage.lastUpdated == nil {
                NotchEmptyState(symbol: "sparkles", title: "Reading your logs…", message: "The first look through Claude Code and Codex history takes a few seconds. After that, only new lines are read.") {
                    ProgressView().controlSize(.small)
                }
            } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    switch page {
                    case .overview: overview
                    case .claude: claudePage
                    case .codex: codexPage
                    }
                }
                .padding(.bottom, 4)
                .animation(Motion.animation(.content, settings), value: page)
            }
            }
        }
        .onAppear { usage.start() }
        .onDisappear { usage.stop() }
    }

    // MARK: Pages

    @ViewBuilder
    private var overview: some View {
        let claudeToday = usage.today(usage.claude)
        let claudeMonth = usage.total(usage.claude, last: 30)
        let codexToday = usage.today(usage.codex)
        HStack(spacing: 8) {
            ProviderCard(name: "Claude Code", symbol: "asterisk", tint: Color(red: 0.85, green: 0.5, blue: 0.35), available: usage.hasClaudeLogs) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(BrimFormat.tokens(claudeToday.tokens)).font(.notch(19, weight: .bold)).foregroundStyle(.white)
                    Text("tokens today").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                    Spacer()
                    Text(money(claudeToday.cost))
                        .font(.notch(11, weight: .bold))
                        .foregroundStyle(Theme.green)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(Capsule().fill(Theme.green.opacity(0.15)))
                }
                Text("Last 30 days: \(BrimFormat.tokens(claudeMonth.tokens)) tokens · \(money(claudeMonth.cost))")
                    .font(.notch(10.5))
                    .foregroundStyle(Theme.tertiary)
            }
            ProviderCard(name: "Codex", symbol: "chevron.left.forwardslash.chevron.right", tint: Color(white: 0.8), available: usage.hasCodexLogs) {
                LimitRow(title: "Session", limit: usage.codexSession)
                LimitRow(title: "Weekly", limit: usage.codexWeekly)
                Text("\(BrimFormat.tokens(codexToday.tokens)) tokens today")
                    .font(.notch(10.5))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        HStack(spacing: 6) {
            Image(systemName: "dollarsign.circle").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.tertiary)
            Text("API estimate today").font(.notch(11, weight: .medium)).foregroundStyle(Theme.secondary)
            Text(money(claudeToday.cost)).font(.notch(13, weight: .bold)).foregroundStyle(.white)
            Text("\(BrimFormat.tokens(claudeToday.tokens + codexToday.tokens)) tokens today").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
            Spacer()
            Text("Last 30 days: \(money(claudeMonth.cost)) · \(BrimFormat.tokens(claudeMonth.tokens + usage.total(usage.codex, last: 30).tokens)) tokens")
                .font(.notch(10.5, weight: .medium))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .notchCard(padding: 0)
        ForecastCard(source: usage.claude)
        DailyCard(source: usage.claude, title: "Claude Code API estimate per day", showsCost: true)
        StreakCard(source: usage.claude.merging(usage.codex) { lhs, rhs in var day = lhs; day.add(rhs); return day })
        footnote
    }

    @ViewBuilder
    private var claudePage: some View {
        if usage.hasClaudeLogs {
            ForecastCard(source: usage.claude)
            ModelMixCard(source: usage.claude)
            DailyCard(source: usage.claude, title: "Tokens and API estimate per day", showsCost: true)
            StreakCard(source: usage.claude)
            footnote
        } else {
            NotchEmptyState(symbol: "asterisk", title: "No Claude Code logs", message: "Claude Code keeps its logs in ~/.claude/projects. Use it once and your usage appears here.")
                .frame(height: 160)
        }
    }

    @ViewBuilder
    private var codexPage: some View {
        if usage.hasCodexLogs {
            HStack(spacing: 8) {
                LimitCard(title: "Session limit", limit: usage.codexSession)
                LimitCard(title: "Weekly limit", limit: usage.codexWeekly)
            }
            DailyCard(source: usage.codex, title: "Codex tokens per day", showsCost: false)
            StreakCard(source: usage.codex)
            footnote
        } else {
            NotchEmptyState(symbol: "chevron.left.forwardslash.chevron.right", title: "No Codex logs", message: "Codex keeps its logs in ~/.codex/sessions. Use it once and your usage appears here.")
                .frame(height: 160)
        }
    }

    private var footnote: some View {
        Text("From local Claude Code and Codex logs. Costs use published API rates; subscription charges and use on other devices are separate.")
            .font(.notch(9.5))
            .foregroundStyle(Theme.tertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

func money(_ value: Double) -> String {
    value >= 1000 ? String(format: "$%.0f", value) : String(format: "$%.2f", value)
}

extension BrimFormat {
    /// 1.2B, 70.7M, 238K.
    static func tokens(_ count: Int) -> String {
        let value = Double(count)
        switch value {
        case 1e9...: return String(format: "%.1fB", value / 1e9)
        case 1e6...: return String(format: "%.1fM", value / 1e6)
        case 1e3...: return String(format: "%.0fK", value / 1e3)
        default: return "\(count)"
        }
    }
}

// MARK: - Cards

private struct ProviderCard<Content: View>: View {
    let name: String
    let symbol: String
    let tint: Color
    let available: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10.5, weight: .bold)).foregroundStyle(tint)
                Text(name).font(.notch(12, weight: .semibold)).foregroundStyle(.white)
            }
            if available {
                content
            } else {
                Text("No logs on this Mac").font(.notch(11)).foregroundStyle(Theme.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .notchCard(padding: 10)
    }
}

private struct LimitRow: View {
    let title: String
    let limit: AIUsageService.Limit?

    var body: some View {
        HStack(spacing: 6) {
            Text(limit.map { "\(Int($0.usedPercent))%" } ?? "—")
                .font(.notch(13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, alignment: .leading)
            Text(title).font(.notch(10.5)).foregroundStyle(Theme.tertiary).frame(width: 48, alignment: .leading)
            LevelBar(value: (limit?.usedPercent ?? 0) / 100, tint: tint, height: 4)
        }
    }

    private var tint: Color {
        let used = limit?.usedPercent ?? 0
        return used > 85 ? Theme.red : (used > 60 ? Theme.orange : Theme.green)
    }
}

private struct LimitCard: View {
    let title: String
    let limit: AIUsageService.Limit?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                ProgressRing(progress: (limit?.usedPercent ?? 0) / 100, lineWidth: 5, tint: (limit?.usedPercent ?? 0) > 85 ? Theme.red : Theme.green)
                Text(limit.map { "\(Int($0.usedPercent))%" } ?? "—").font(.notch(12, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.notch(12, weight: .semibold)).foregroundStyle(.white)
                if let resets = limit?.resetsAt {
                    Text("Resets \(resets.formatted(.relative(presentation: .named)))").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                }
                if let minutes = limit?.windowMinutes, minutes > 0 {
                    Text(minutes >= 1440 ? "\(minutes / 1440)-day window" : "\(minutes / 60)-hour window").font(.notch(10)).foregroundStyle(Theme.tertiary)
                }
            }
            Spacer()
        }
        .notchCard(padding: 10)
    }
}

private struct ForecastCard: View {
    let source: [String: AIUsageService.Day]
    @Environment(AIUsageService.self) private var usage

    var body: some View {
        let forecast = usage.forecast(source)
        let days = usage.days(source, last: 14)
        let peak = max(0.01, days.map(\.day.cost).max() ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Forecast", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.notch(10.5, weight: .bold))
                    .foregroundStyle(Theme.green)
                Spacer()
                if forecast.trend != 0 {
                    Label("\(Int(abs(forecast.trend * 100)))%", systemImage: forecast.trend > 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.notch(10.5, weight: .bold))
                        .foregroundStyle(forecast.trend > 0 ? Theme.orange : Theme.green)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(Capsule().fill((forecast.trend > 0 ? Theme.orange : Theme.green).opacity(0.15)))
                }
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Projected 30 days").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                    Text(money(forecast.projected)).font(.notch(18, weight: .bold)).foregroundStyle(.white)
                    Text("\(money(forecast.perDay)) per day").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Today").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                    Text(money(usage.today(source).cost)).font(.notch(18, weight: .bold)).foregroundStyle(.white)
                    Text("7-day pace").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                }
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, entry in
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(index == days.count - 1 ? Theme.green : Theme.green.opacity(0.45))
                        .frame(height: max(3, 30 * entry.day.cost / peak))
                        .frame(maxWidth: .infinity)
                        .help("\(entry.date.formatted(.dateTime.weekday().day())): \(money(entry.day.cost))")
                }
            }
            .frame(height: 30, alignment: .bottom)
        }
        .notchCard(padding: 12)
    }
}

private struct ModelMixCard: View {
    let source: [String: AIUsageService.Day]
    @Environment(AIUsageService.self) private var usage

    private let colors: [Color] = [Color(red: 0.75, green: 0.45, blue: 1), Theme.orange, Theme.accent, Theme.green, Theme.yellow, Theme.red]

    var body: some View {
        let models = usage.total(source, last: 30).models.sorted { $0.value > $1.value }
        let total = max(1, models.map(\.value).reduce(0, +))
        VStack(alignment: .leading, spacing: 7) {
            Label("Model mix · 30 days", systemImage: "square.stack.3d.up.fill")
                .font(.notch(10.5, weight: .bold))
                .foregroundStyle(Theme.secondary)
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(Array(models.enumerated()), id: \.offset) { index, model in
                        Capsule()
                            .fill(colors[index % colors.count])
                            .frame(width: max(3, geometry.size.width * CGFloat(model.value) / CGFloat(total) - 2))
                    }
                }
            }
            .frame(height: 6)
            HStack(spacing: 12) {
                ForEach(Array(models.prefix(4).enumerated()), id: \.offset) { index, model in
                    HStack(spacing: 4) {
                        Circle().fill(colors[index % colors.count]).frame(width: 6, height: 6)
                        Text(AIUsageService.prettyModel(model.key)).font(.notch(10.5, weight: .semibold)).foregroundStyle(Theme.secondary)
                        Text("\(Int(Double(model.value) / Double(total) * 100))%").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                    }
                }
            }
        }
        .notchCard(padding: 12)
    }
}

private struct DailyCard: View {
    let source: [String: AIUsageService.Day]
    let title: String
    let showsCost: Bool
    @Environment(AIUsageService.self) private var usage

    var body: some View {
        let days = usage.days(source, last: 30).filter { $0.day.tokens > 0 }.reversed()
        let peak = max(1, days.map(\.day.tokens).max() ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: "calendar").font(.notch(10.5, weight: .bold)).foregroundStyle(Theme.secondary)
                Spacer()
                Text("\(days.count) active days").font(.notch(10)).foregroundStyle(Theme.tertiary)
            }
            if days.isEmpty {
                Text("No use in the last 30 days.").font(.notch(11)).foregroundStyle(Theme.tertiary)
            }
            ForEach(Array(days.prefix(10).enumerated()), id: \.offset) { _, entry in
                HStack(spacing: 8) {
                    Text(label(entry.date))
                        .font(.notch(10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 56, alignment: .leading)
                    LevelBar(value: Double(entry.day.tokens) / Double(peak), tint: Theme.green, height: 6)
                    Text(BrimFormat.tokens(entry.day.tokens))
                        .font(.notch(10.5))
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 48, alignment: .trailing)
                    if showsCost {
                        Text(money(entry.day.cost))
                            .font(.notch(11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 58, alignment: .trailing)
                    }
                }
            }
        }
        .notchCard(padding: 12)
    }

    private func label(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "Today" : date.formatted(.dateTime.weekday(.abbreviated).day())
    }
}

private struct StreakCard: View {
    let source: [String: AIUsageService.Day]
    @Environment(AIUsageService.self) private var usage

    var body: some View {
        let streak = usage.streak(source)
        let days = usage.days(source, last: 30)
        let peak = max(1, days.map(\.day.tokens).max() ?? 1)
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("Streak", systemImage: "flame.fill").font(.notch(10.5, weight: .bold)).foregroundStyle(Theme.orange)
                Spacer()
                Text("\(days.filter { $0.day.tokens > 0 }.count) active days").font(.notch(10)).foregroundStyle(Theme.tertiary)
            }
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("CURRENT STREAK").font(.notch(9, weight: .bold)).foregroundStyle(Theme.tertiary)
                    Text("\(streak.current) day\(streak.current == 1 ? "" : "s")").font(.notch(13, weight: .bold)).foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("LONGEST IN 30 DAYS").font(.notch(9, weight: .bold)).foregroundStyle(Theme.tertiary)
                    Text("\(streak.longest) day\(streak.longest == 1 ? "" : "s")").font(.notch(13, weight: .bold)).foregroundStyle(.white)
                }
            }
            HStack(spacing: 3) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, entry in
                    let intensity = Double(entry.day.tokens) / Double(peak)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(entry.day.tokens > 0 ? Theme.green.opacity(0.3 + 0.7 * intensity) : Color.white.opacity(0.07))
                        .frame(height: 14)
                        .frame(maxWidth: .infinity)
                        .overlay {
                            if index == days.count - 1 {
                                RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
                            }
                        }
                        .help(entry.date.formatted(.dateTime.weekday().day().month()))
                }
            }
            HStack {
                Text(days.first?.date.formatted(.dateTime.weekday(.abbreviated).day()) ?? "").font(.notch(9.5, weight: .semibold)).foregroundStyle(Theme.tertiary)
                Spacer()
                Text("Today").font(.notch(9.5, weight: .semibold)).foregroundStyle(Theme.tertiary)
            }
        }
        .notchCard(padding: 12)
    }
}
