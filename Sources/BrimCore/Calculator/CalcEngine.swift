import Foundation

/// Evaluates what people type into a calculator: arithmetic with natural percentages
/// ("200 + 10%" is 220, "15% of 80" is 12), functions and constants, unit conversions
/// ("30cm in ft", "90f to c") and currency conversions given exchange rates.
public enum CalcEngine {
    public enum Outcome: Equatable, Sendable {
        case value(Double, unit: String?)
        /// A currency conversion that needs rates for these ISO codes.
        case needsRates(from: String, to: String, amount: Double)
        case invalid
    }

    /// `rate(from, to)` returns how many `to` one `from` buys, if known.
    public static func evaluate(_ input: String, ans: Double? = nil, rate: ((String, String) -> Double?)? = nil) -> Outcome {
        let text = normalise(input)
        guard !text.isEmpty else { return .invalid }

        if let conversion = splitConversion(text) {
            if let outcome = convert(conversion.left, to: conversion.right, ans: ans, rate: rate) {
                return outcome
            }
        }
        if let value = try? Parser.evaluate(text, ans: ans) {
            return value.isFinite ? .value(value, unit: nil) : .invalid
        }
        return .invalid
    }

    /// Whether the input looks like something worth showing a result for (not a bare
    /// number or a half-typed word).
    public static func isExpression(_ input: String) -> Bool {
        let text = normalise(input)
        guard !text.isEmpty else { return false }
        if Double(text) != nil { return false }
        return text.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/^%!()°")) != nil
            || splitConversion(text) != nil
            || Parser.functionNames.contains { text.contains($0) }
            || Parser.constantNames.contains(text)
    }

    // MARK: Formatting

    public static func format(_ value: Double, locale: Locale = .current) -> String {
        if value == 0 { return "0" }
        let magnitude = abs(value)
        if magnitude >= 1e15 || magnitude < 1e-7 {
            return String(format: "%.6g", value)
        }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = magnitude >= 1000 ? 4 : 10
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    // MARK: Conversions

    private static func normalise(_ input: String) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let replacements: [(String, String)] = [
            ("×", "*"), ("÷", "/"), ("−", "-"), ("–", "-"), ("**", "^"), ("√", "sqrt "), ("→", " to "), ("->", " to "), ("=", ""),
        ]
        for (from, to) in replacements { text = text.replacingOccurrences(of: from, with: to) }
        // "1,234.5" → "1234.5": commas between digit groups are grouping, not separators.
        text = text.replacingOccurrences(of: #"(?<=\d),(?=\d{3}\b)"#, with: "", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func splitConversion(_ text: String) -> (left: String, right: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"\s(in|to|as|into)\s"#) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let last = matches.last, let range = Range(last.range, in: text) else { return nil }
        let left = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let right = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !left.isEmpty, !right.isEmpty else { return nil }
        guard Units.lookup(right) != nil || Currency.code(right) != nil else { return nil }
        return (left, right)
    }

    private static func convert(_ left: String, to target: String, ans: Double?, rate: ((String, String) -> Double?)?) -> Outcome? {
        // Currency: "$50", "50 usd", "50usd".
        if let toCode = Currency.code(target), let (amountText, fromCode) = Currency.split(left) {
            guard let amount = try? Parser.evaluate(amountText.isEmpty ? "1" : amountText, ans: ans) else { return .invalid }
            if fromCode == toCode { return .value(amount, unit: toCode.uppercased()) }
            guard let factor = rate?(fromCode.uppercased(), toCode.uppercased()) else {
                return .needsRates(from: fromCode.uppercased(), to: toCode.uppercased(), amount: amount)
            }
            return .value(amount * factor, unit: toCode.uppercased())
        }
        guard let toUnit = Units.lookup(target) else { return nil }
        // Split the trailing unit off the left side: "30cm", "12 in", "1.5 kg".
        guard let match = left.range(of: #"([a-z°/²³"']+[0-9]?)$"#, options: .regularExpression) else { return nil }
        let unitText = String(left[match]).trimmingCharacters(in: .whitespaces)
        let amountText = String(left[..<match.lowerBound]).trimmingCharacters(in: .whitespaces)
        guard let fromUnit = Units.lookup(unitText), fromUnit.dimension == toUnit.dimension else { return nil }
        guard let amount = try? Parser.evaluate(amountText.isEmpty ? "1" : amountText, ans: ans) else { return .invalid }
        let base = fromUnit.toBase(amount)
        return .value(toUnit.fromBase(base), unit: toUnit.symbol)
    }
}

// MARK: - Units

struct Unit: Sendable {
    enum Dimension: Sendable { case length, mass, volume, time, data, speed, area, temperature }
    let dimension: Dimension
    let symbol: String
    let toBase: @Sendable (Double) -> Double
    let fromBase: @Sendable (Double) -> Double

    init(_ dimension: Dimension, _ symbol: String, factor: Double) {
        self.dimension = dimension
        self.symbol = symbol
        toBase = { $0 * factor }
        fromBase = { $0 / factor }
    }

    init(_ dimension: Dimension, _ symbol: String, toBase: @escaping @Sendable (Double) -> Double, fromBase: @escaping @Sendable (Double) -> Double) {
        self.dimension = dimension
        self.symbol = symbol
        self.toBase = toBase
        self.fromBase = fromBase
    }
}

enum Units {
    private static let table: [([String], Unit)] = [
        (["mm", "millimeter", "millimeters", "millimetre", "millimetres"], Unit(.length, "mm", factor: 0.001)),
        (["cm", "centimeter", "centimeters", "centimetre", "centimetres"], Unit(.length, "cm", factor: 0.01)),
        (["m", "meter", "meters", "metre", "metres"], Unit(.length, "m", factor: 1)),
        (["km", "kilometer", "kilometers", "kilometre", "kilometres"], Unit(.length, "km", factor: 1000)),
        (["in", "inch", "inches", "\""], Unit(.length, "in", factor: 0.0254)),
        (["ft", "foot", "feet", "'"], Unit(.length, "ft", factor: 0.3048)),
        (["yd", "yard", "yards"], Unit(.length, "yd", factor: 0.9144)),
        (["mi", "mile", "miles"], Unit(.length, "mi", factor: 1609.344)),
        (["nmi"], Unit(.length, "nmi", factor: 1852)),

        (["mg", "milligram", "milligrams"], Unit(.mass, "mg", factor: 1e-6)),
        (["g", "gram", "grams"], Unit(.mass, "g", factor: 0.001)),
        (["kg", "kilo", "kilos", "kilogram", "kilograms"], Unit(.mass, "kg", factor: 1)),
        (["t", "tonne", "tonnes"], Unit(.mass, "t", factor: 1000)),
        (["oz", "ounce", "ounces"], Unit(.mass, "oz", factor: 0.028349523125)),
        (["lb", "lbs", "pound", "pounds"], Unit(.mass, "lb", factor: 0.45359237)),
        (["st", "stone", "stones"], Unit(.mass, "st", factor: 6.35029318)),

        (["ml", "milliliter", "milliliters", "millilitre", "millilitres"], Unit(.volume, "ml", factor: 0.001)),
        (["cl"], Unit(.volume, "cl", factor: 0.01)),
        (["dl"], Unit(.volume, "dl", factor: 0.1)),
        (["l", "liter", "liters", "litre", "litres"], Unit(.volume, "L", factor: 1)),
        (["gal", "gallon", "gallons"], Unit(.volume, "gal", factor: 3.785411784)),
        (["qt", "quart", "quarts"], Unit(.volume, "qt", factor: 0.946352946)),
        (["pt", "pint", "pints"], Unit(.volume, "pt", factor: 0.473176473)),
        (["cup", "cups"], Unit(.volume, "cups", factor: 0.2365882365)),
        (["floz"], Unit(.volume, "fl oz", factor: 0.0295735295625)),
        (["tbsp", "tablespoon", "tablespoons"], Unit(.volume, "tbsp", factor: 0.01478676478125)),
        (["tsp", "teaspoon", "teaspoons"], Unit(.volume, "tsp", factor: 0.00492892159375)),

        (["ms", "millisecond", "milliseconds"], Unit(.time, "ms", factor: 0.001)),
        (["s", "sec", "secs", "second", "seconds"], Unit(.time, "s", factor: 1)),
        (["min", "mins", "minute", "minutes"], Unit(.time, "min", factor: 60)),
        (["h", "hr", "hrs", "hour", "hours"], Unit(.time, "h", factor: 3600)),
        (["d", "day", "days"], Unit(.time, "days", factor: 86400)),
        (["wk", "week", "weeks"], Unit(.time, "weeks", factor: 604_800)),
        (["mo", "month", "months"], Unit(.time, "months", factor: 2_629_746)),
        (["yr", "year", "years"], Unit(.time, "years", factor: 31_556_952)),

        (["bit", "bits"], Unit(.data, "bits", factor: 0.125)),
        (["b", "byte", "bytes"], Unit(.data, "B", factor: 1)),
        (["kb", "kilobyte", "kilobytes"], Unit(.data, "KB", factor: 1e3)),
        (["mb", "megabyte", "megabytes"], Unit(.data, "MB", factor: 1e6)),
        (["gb", "gigabyte", "gigabytes"], Unit(.data, "GB", factor: 1e9)),
        (["tb", "terabyte", "terabytes"], Unit(.data, "TB", factor: 1e12)),
        (["kib"], Unit(.data, "KiB", factor: 1024)),
        (["mib"], Unit(.data, "MiB", factor: 1_048_576)),
        (["gib"], Unit(.data, "GiB", factor: 1_073_741_824)),
        (["tib"], Unit(.data, "TiB", factor: 1_099_511_627_776)),

        (["m/s", "mps"], Unit(.speed, "m/s", factor: 1)),
        (["km/h", "kmh", "kph"], Unit(.speed, "km/h", factor: 1 / 3.6)),
        (["mph"], Unit(.speed, "mph", factor: 0.44704)),
        (["kn", "knot", "knots"], Unit(.speed, "kn", factor: 0.514444)),

        (["m2", "m²", "sqm"], Unit(.area, "m²", factor: 1)),
        (["km2", "km²"], Unit(.area, "km²", factor: 1e6)),
        (["ft2", "ft²", "sqft"], Unit(.area, "ft²", factor: 0.09290304)),
        (["acre", "acres"], Unit(.area, "acres", factor: 4046.8564224)),
        (["ha", "hectare", "hectares"], Unit(.area, "ha", factor: 10000)),

        (["c", "°c", "celsius"], Unit(.temperature, "°C", toBase: { $0 }, fromBase: { $0 })),
        (["f", "°f", "fahrenheit"], Unit(.temperature, "°F", toBase: { ($0 - 32) * 5 / 9 }, fromBase: { $0 * 9 / 5 + 32 })),
        (["k", "kelvin"], Unit(.temperature, "K", toBase: { $0 - 273.15 }, fromBase: { $0 + 273.15 })),
    ]

    private static let index: [String: Unit] = {
        var result: [String: Unit] = [:]
        for (aliases, unit) in table {
            for alias in aliases { result[alias] = unit }
        }
        return result
    }()

    static func lookup(_ text: String) -> Unit? {
        index[text.trimmingCharacters(in: .whitespaces).lowercased()]
    }
}

enum Currency {
    static let symbols: [String: String] = ["$": "usd", "€": "eur", "£": "gbp", "¥": "jpy", "₹": "inr", "₩": "krw", "₽": "rub", "₺": "try", "₿": "btc"]
    static let codes: Set<String> = [
        "usd", "eur", "gbp", "jpy", "inr", "cny", "aud", "cad", "chf", "hkd", "sgd", "sek", "nok", "dkk", "nzd", "krw",
        "mxn", "brl", "zar", "rub", "try", "pln", "czk", "huf", "ils", "aed", "sar", "thb", "idr", "myr", "php", "twd",
        "vnd", "pkr", "bdt", "lkr", "npr", "egp", "ngn", "kes", "ars", "clp", "cop", "pen", "uah", "ron", "bgn", "isk",
        "qar", "kwd", "bhd", "omr", "jod", "mad",
    ]
    static let names: [String: String] = [
        "dollar": "usd", "dollars": "usd", "euro": "eur", "euros": "eur", "pound sterling": "gbp", "yen": "jpy",
        "rupee": "inr", "rupees": "inr", "yuan": "cny",
    ]

    static func code(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespaces).lowercased()
        if codes.contains(key) { return key }
        return symbols[key] ?? names[key]
    }

    /// Splits "$50", "50 usd", "50usd", "usd 50" into amount text and code.
    static func split(_ text: String) -> (String, String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let first = trimmed.first, let code = symbols[String(first)] {
            return (String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces), code)
        }
        if let range = trimmed.range(of: #"[a-z]+$"#, options: .regularExpression), let code = code(String(trimmed[range])) {
            return (String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespaces), code)
        }
        if let range = trimmed.range(of: #"^[a-z]+"#, options: .regularExpression), let code = code(String(trimmed[range])) {
            return (String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces), code)
        }
        return nil
    }
}

// MARK: - Parser

/// Recursive-descent arithmetic. Percentages carry a flag so `a + b%` means
/// "a plus b percent of a".
private struct Parser {
    enum Token: Equatable {
        case number(Double)
        case ident(String)
        case op(Character)
    }

    struct Value {
        var number: Double
        var isPercent = false
    }

    struct Failure: Error {}

    static let functionNames = ["sqrt", "cbrt", "abs", "ln", "log", "log10", "log2", "exp", "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "round", "floor", "ceil", "sign"]
    static let constantNames: Set<String> = ["pi", "π", "e", "tau", "τ", "phi", "ans"]

    private var tokens: [Token] = []
    private var position = 0
    private let ans: Double?

    init(_ text: String, ans: Double?) throws {
        self.ans = ans
        tokens = try Self.tokenize(text)
    }

    static func evaluate(_ text: String, ans: Double?) throws -> Double {
        var parser = try Parser(text, ans: ans)
        return try parser.parse()
    }

    mutating func parse() throws -> Double {
        guard !tokens.isEmpty else { throw Failure() }
        let value = try expression()
        guard position == tokens.count else { throw Failure() }
        return value.number
    }

    private static func tokenize(_ text: String) throws -> [Token] {
        var result: [Token] = []
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            if char.isWhitespace {
                index = text.index(after: index)
            } else if char.isNumber || char == "." {
                var end = index
                var sawExponent = false
                while end < text.endIndex {
                    let c = text[end]
                    if c.isNumber || c == "." || c == "_" {
                        end = text.index(after: end)
                    } else if c == "e", !sawExponent {
                        // Scientific notation only when digits follow: 1e3, 2.5e-4.
                        let next = text.index(after: end)
                        var digitStart = next
                        if digitStart < text.endIndex, text[digitStart] == "-" || text[digitStart] == "+" { digitStart = text.index(after: digitStart) }
                        guard digitStart < text.endIndex, text[digitStart].isNumber else { break }
                        sawExponent = true
                        end = digitStart
                    } else {
                        break
                    }
                }
                let literal = text[index..<end].replacingOccurrences(of: "_", with: "")
                guard let number = Double(literal) else { throw Failure() }
                result.append(.number(number))
                index = end
            } else if char.isLetter || char == "π" || char == "τ" {
                var end = index
                while end < text.endIndex, text[end].isLetter || text[end].isNumber || text[end] == "π" || text[end] == "τ" {
                    end = text.index(after: end)
                }
                result.append(.ident(String(text[index..<end])))
                index = end
            } else if "+-*/^%()!°,".contains(char) {
                result.append(.op(char))
                index = text.index(after: index)
            } else {
                throw Failure()
            }
        }
        return result
    }

    private var current: Token? { position < tokens.count ? tokens[position] : nil }

    private mutating func expression() throws -> Value {
        var left = try term()
        while let token = current, case .op(let op) = token, op == "+" || op == "-" {
            position += 1
            let right = try term()
            if right.isPercent {
                left = Value(number: op == "+" ? left.number * (1 + right.number) : left.number * (1 - right.number))
            } else {
                left = Value(number: op == "+" ? left.number + right.number : left.number - right.number)
            }
        }
        return left
    }

    private mutating func term() throws -> Value {
        var left = try unary()
        while let token = current {
            switch token {
            case .op("*"):
                position += 1
                left = Value(number: left.number * (try unary()).number)
            case .op("/"):
                position += 1
                let right = try unary()
                left = Value(number: left.number / right.number)
            case .ident("of"):
                position += 1
                left = Value(number: left.number * (try unary()).number)
            case .ident("x"), .ident("mod"):
                position += 1
                let right = try unary().number
                if case .ident("mod") = token {
                    left = Value(number: left.number.truncatingRemainder(dividingBy: right))
                } else {
                    left = Value(number: left.number * right)
                }
            case .number, .ident, .op("("):
                // Implicit multiplication: 2pi, 3(4+1), (1+2)(3+4).
                left = Value(number: left.number * (try power()).number)
            default:
                return left
            }
        }
        return left
    }

    private mutating func unary() throws -> Value {
        if case .op(let op)? = current, op == "-" || op == "+" {
            position += 1
            let value = try unary()
            return Value(number: op == "-" ? -value.number : value.number, isPercent: value.isPercent)
        }
        return try power()
    }

    private mutating func power() throws -> Value {
        let base = try postfix()
        if case .op("^")? = current {
            position += 1
            let exponent = try unary()
            return Value(number: Foundation.pow(base.number, exponent.number))
        }
        return base
    }

    private mutating func postfix() throws -> Value {
        var value = try primary()
        while case .op(let op)? = current {
            switch op {
            case "%":
                value = Value(number: value.number / 100, isPercent: true)
            case "!":
                value = Value(number: Self.factorial(value.number))
            case "°":
                value = Value(number: value.number * .pi / 180)
            default:
                return value
            }
            position += 1
        }
        return value
    }

    private mutating func primary() throws -> Value {
        guard let token = current else { throw Failure() }
        position += 1
        switch token {
        case .number(let number):
            return Value(number: number)
        case .op("("):
            let value = try expression()
            guard case .op(")")? = current else { throw Failure() }
            position += 1
            return value
        case .ident(let name):
            if let constant = constant(name) { return Value(number: constant) }
            guard Self.functionNames.contains(name) else { throw Failure() }
            let argument = try power().number
            return Value(number: try Self.apply(name, argument))
        default:
            throw Failure()
        }
    }

    private func constant(_ name: String) -> Double? {
        switch name {
        case "pi", "π": .pi
        case "e": M_E
        case "tau", "τ": 2 * .pi
        case "phi": (1 + 5.0.squareRoot()) / 2
        case "ans": ans
        default: nil
        }
    }

    private static func apply(_ name: String, _ x: Double) throws -> Double {
        switch name {
        case "sqrt": return x.squareRoot()
        case "cbrt": return Foundation.cbrt(x)
        case "abs": return abs(x)
        case "ln": return Foundation.log(x)
        case "log", "log10": return Foundation.log10(x)
        case "log2": return Foundation.log2(x)
        case "exp": return Foundation.exp(x)
        case "sin": return Foundation.sin(x)
        case "cos": return Foundation.cos(x)
        case "tan": return Foundation.tan(x)
        case "asin": return Foundation.asin(x)
        case "acos": return Foundation.acos(x)
        case "atan": return Foundation.atan(x)
        case "sinh": return Foundation.sinh(x)
        case "cosh": return Foundation.cosh(x)
        case "tanh": return Foundation.tanh(x)
        case "round": return x.rounded()
        case "floor": return x.rounded(.down)
        case "ceil": return x.rounded(.up)
        case "sign": return x == 0 ? 0 : (x > 0 ? 1 : -1)
        default: throw Failure()
        }
    }

    private static func factorial(_ n: Double) -> Double {
        guard n >= 0 else { return .nan }
        if n == n.rounded(), n <= 170 {
            return (1...max(1, Int(n))).reduce(1.0) { $0 * Double($1) }
        }
        return Foundation.tgamma(n + 1)
    }
}
