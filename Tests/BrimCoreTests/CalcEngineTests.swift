import Foundation
import Testing
@testable import BrimCore

@Suite("Calculator")
struct CalcEngineTests {
    private func value(_ input: String, ans: Double? = nil, rate: ((String, String) -> Double?)? = nil) -> Double? {
        if case .value(let number, _) = CalcEngine.evaluate(input, ans: ans, rate: rate) { return number }
        return nil
    }

    private func unit(_ input: String) -> String? {
        if case .value(_, let unit) = CalcEngine.evaluate(input) { return unit }
        return nil
    }

    @Test func arithmeticAndPrecedence() {
        #expect(value("1 + 2 * 3") == 7)
        #expect(value("(1 + 2) * 3") == 9)
        #expect(value("2^10") == 1024)
        #expect(value("-2^2") == -4)
        #expect(value("10 / 4") == 2.5)
        #expect(value("3 × 4 ÷ 2") == 6)
        #expect(value("1,234 + 1") == 1235)
        #expect(value("1e3 + 1") == 1001)
    }

    @Test func percentagesReadNaturally() {
        #expect(abs(value("200 + 10%")! - 220) < 1e-9)
        #expect(abs(value("200 - 10%")! - 180) < 1e-9)
        #expect(abs(value("15% of 80")! - 12) < 1e-9)
        #expect(abs(value("12 * 4.5 + 10%")! - 59.4) < 1e-9)
        #expect(value("50 * 10%") == 5)
    }

    @Test func functionsAndConstants() {
        #expect(value("sqrt(16)") == 4)
        #expect(value("sqrt 2")! > 1.414)
        #expect(abs(value("2pi")! - 2 * .pi) < 1e-12)
        #expect(value("5!") == 120)
        #expect(abs(value("sin(90°)")! - 1) < 1e-12)
        #expect(value("log(1000)") == 3)
        #expect(value("ans * 2", ans: 21) == 42)
    }

    @Test func unitConversions() {
        #expect(abs(value("30cm in ft")! - 0.984251968503937) < 1e-9)
        #expect(unit("30cm in ft") == "ft")
        #expect(abs(value("90f to c")! - 32.2222222) < 1e-6)
        #expect(abs(value("12 cm to in")! - 4.7244094) < 1e-6)
        #expect(abs(value("1.5 kg in lb")! - 3.30693393) < 1e-6)
        #expect(abs(value("2 hours in min")! - 120) < 1e-9)
        #expect(abs(value("1 gib to mb")! - 1073.741824) < 1e-6)
        #expect(value("5 kg in ft") == nil)
    }

    @Test func currencies() {
        #expect(CalcEngine.evaluate("50 usd in eur") == .needsRates(from: "USD", to: "EUR", amount: 50))
        #expect(value("$50 to eur", rate: { from, to in from == "USD" && to == "EUR" ? 0.9 : nil }) == 45)
    }

    @Test func rejectsNonsense() {
        #expect(CalcEngine.evaluate("hello") == .invalid)
        #expect(CalcEngine.evaluate("2 +") == .invalid)
        #expect(!CalcEngine.isExpression("42"))
        #expect(CalcEngine.isExpression("4 + 2"))
    }

    @Test func formatsResults() {
        let locale = Locale(identifier: "en_US_POSIX")
        #expect(CalcEngine.format(1234567.5, locale: locale).contains("1"))
        #expect(CalcEngine.format(0.1 + 0.2, locale: locale) == "0.3")
        #expect(CalcEngine.format(1e20, locale: locale) == "1e+20")
    }
}

@Suite("Natural dates")
struct NaturalDateTests {
    @Test func extractsDateAndTitle() {
        let parsed = NaturalDate.parse("Lunch with Sam tomorrow at 1pm")
        #expect(parsed.title == "Lunch with Sam")
        #expect(parsed.hasTime)
        #expect(parsed.date != nil)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        #expect(Calendar.current.isDate(parsed.date!, inSameDayAs: tomorrow))
    }

    @Test func dateWithoutTimeIsAllDay() {
        let parsed = NaturalDate.parse("Dentist tomorrow")
        #expect(parsed.title == "Dentist")
        #expect(!parsed.hasTime)
    }

    @Test func plainTextHasNoDate() {
        let parsed = NaturalDate.parse("Buy milk")
        #expect(parsed.title == "Buy milk")
        #expect(parsed.date == nil)
    }

    @Test func tags() {
        let (text, tag) = NaturalDate.extractTag("Standup 10am @Work")
        #expect(text == "Standup 10am")
        #expect(tag == "Work")
    }
}
