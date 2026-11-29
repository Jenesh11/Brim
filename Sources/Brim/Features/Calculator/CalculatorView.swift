import AppKit
import BrimCore
import Observation
import SwiftUI

/// Calculator state that outlives the tab: the line being typed, history and exchange
/// rates (fetched only when a currency conversion is typed, then cached for 12 hours).
@MainActor
@Observable
final class CalculatorModel {
    struct Entry: Identifiable, Codable, Equatable {
        var id = UUID()
        var input: String
        var result: String
        var value: Double
    }

    var input = ""
    private(set) var history: [Entry] = JSONStore.load("calculator-history.json", as: [Entry].self) ?? []
    private(set) var ratesLoading = false
    private(set) var ratesError = false

    @ObservationIgnored private var usdRates: [String: Double] = Prefs.value("fxRates", [String: Double]())
    @ObservationIgnored private var ratesDate = Date(timeIntervalSince1970: Prefs.value("fxRatesDate", 0.0))
    /// Bumped when rates arrive so the result recomputes.
    private var ratesVersion = 0

    var outcome: CalcEngine.Outcome {
        _ = ratesVersion
        return CalcEngine.evaluate(input, ans: history.first?.value, rate: rate)
    }

    /// The formatted result, or nil when there's nothing worth showing.
    var resultText: String? {
        switch outcome {
        case .value(let value, let unit):
            guard CalcEngine.isExpression(input) || input.lowercased().contains("ans") else { return nil }
            let number = CalcEngine.format(value)
            return unit.map { "\(number) \($0)" } ?? number
        case .needsRates(let from, let to, _):
            // Never change observed state while a view is reading this.
            DispatchQueue.main.async { [weak self] in self?.requestRates() }
            return ratesError ? "No rates for \(from) → \(to)" : "Fetching \(from) → \(to)…"
        case .invalid:
            return nil
        }
    }

    var resultValue: Double? {
        if case .value(let value, _) = outcome { return value }
        return nil
    }

    /// Saves the current line to history and copies the result.
    func commit() {
        guard let value = resultValue, let text = resultText else { return }
        let entry = Entry(input: input, result: text, value: value)
        history.removeAll { $0.input == entry.input }
        history.insert(entry, at: 0)
        history = Array(history.prefix(30))
        JSONStore.save(history, "calculator-history.json")
        copy(text)
        input = ""
    }

    func copy(_ text: String) {
        let plain = text.components(separatedBy: " ").first?.replacingOccurrences(of: ",", with: "") ?? text
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(plain, forType: .string)
    }

    func clearHistory() {
        history.removeAll()
        JSONStore.save(history, "calculator-history.json")
    }

    // MARK: Rates

    private func rate(_ from: String, _ to: String) -> Double? {
        guard let fromRate = usdRates[from], let toRate = usdRates[to], fromRate > 0 else { return nil }
        return toRate / fromRate
    }

    private func requestRates() {
        let stale = Date().timeIntervalSince(ratesDate) > 12 * 3600
        guard (usdRates.isEmpty || stale), !ratesLoading, !ratesError else { return }
        ratesLoading = true
        Task {
            defer { ratesLoading = false }
            guard let url = URL(string: "https://open.er-api.com/v6/latest/USD"),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rates = json["rates"] as? [String: Double], !rates.isEmpty
            else {
                ratesError = usdRates.isEmpty
                return
            }
            usdRates = rates
            ratesDate = Date()
            Prefs.set(rates, "fxRates")
            Prefs.set(ratesDate.timeIntervalSince1970, "fxRatesDate")
            ratesVersion += 1
        }
    }
}

/// Type maths, percentages, units or currencies; the answer appears as you type.
/// Return copies it and keeps it in the history; ↑ brings back the last line.
struct CalculatorView: View {
    @Environment(CalculatorModel.self) private var calc
    @Environment(AppSettings.self) private var settings
    @State private var copiedPulse = 0

    var body: some View {
        @Bindable var calc = calc
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                NotchField(symbol: "plus.forwardslash.minus", symbolTint: Theme.orange, placeholder: "12 * 4.5 + 10%  ·  30cm in ft  ·  50 usd in eur", text: $calc.input, font: .system(size: 17, weight: .medium, design: .rounded), height: 40, onSubmit: commit)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("=")
                        .font(.system(size: 22, weight: .light, design: .rounded))
                        .foregroundStyle(Theme.tertiary)
                    Text(calc.resultText ?? (calc.input.isEmpty ? "" : "…"))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(calc.resultValue == nil ? Theme.tertiary : .white)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .contentTransition(.numericText())
                        .animation(Motion.animation(.micro, settings), value: calc.resultText)
                        .textSelection(.enabled)
                    Spacer()
                    if let text = calc.resultText, calc.resultValue != nil {
                        IconButton(symbol: copiedPulse > 0 ? "checkmark" : "doc.on.doc", size: 12, diameter: 28, help: "Copy result") {
                            calc.copy(text)
                            copiedPulse += 1
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedPulse = 0 }
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(height: 40)
                .padding(.horizontal, 4)

                VStack(alignment: .leading, spacing: 5) {
                    exampleRow("percent", ["200 + 10%", "15% of 80", "1,200 - 25%"])
                    exampleRow("function", ["sqrt(2)", "ln(10)", "2^10", "5!", "sin(30°)"])
                    exampleRow("arrow.left.arrow.right", ["12 cm to in", "90f to c", "50 usd in eur", "2 gb in mb"])
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            HistoryColumn()
                .frame(width: 250)
        }
        .tabKeys(.calculator) { event in
            // ↑ recalls the last calculation into the field.
            if event.keyCode == 126, calc.input.isEmpty, let last = calc.history.first {
                calc.input = last.input
                return true
            }
            return false
        }
    }

    private func commit() {
        guard calc.resultValue != nil else { return }
        withAnimation(Motion.animation(.content, settings)) { calc.commit() }
        Haptics.tap(settings, .levelChange)
    }

    private func exampleRow(_ symbol: String, _ examples: [String]) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Theme.tertiary)
                .frame(width: 14)
            ForEach(examples, id: \.self) { example in
                Button {
                    calc.input = example
                } label: {
                    Text(example)
                        .font(.notch(10.5, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(Capsule().fill(Theme.card))
                }
                .buttonStyle(PressableStyle(pressedScale: 0.92))
            }
        }
    }
}

private struct HistoryColumn: View {
    @Environment(CalculatorModel.self) private var calc
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NotchSectionTitle("History", trailing: calc.history.isEmpty ? nil : "\(calc.history.count)")
            if calc.history.isEmpty {
                Text("Press Return to keep a result here and copy it. Use ans for the last answer.")
                    .font(.notch(11))
                    .foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        ForEach(calc.history) { entry in
                            HistoryRow(entry: entry)
                        }
                    }
                }
                Button("Clear History") {
                    withAnimation(Motion.animation(.content, settings)) { calc.clearHistory() }
                }
                .buttonStyle(PressableStyle(pressedScale: 0.94))
                .font(.notch(10.5, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: CalculatorModel.Entry
    @Environment(CalculatorModel.self) private var calc
    @State private var hovering = false

    var body: some View {
        Button { calc.input = entry.input } label: {
            HStack(spacing: 6) {
                Text(entry.input)
                    .font(.notch(11))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(entry.result)
                    .font(.notch(12, weight: .semibold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.97))
        .trackingHover($hovering)
        .contextMenu {
            Button("Copy Result") { calc.copy(entry.result) }
            Button("Use Again") { calc.input = entry.input }
        }
    }
}
