import SwiftUI

/// Colours and metrics for content drawn on the black notch.
enum Theme {
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.62)
    static let tertiary = Color.white.opacity(0.38)
    static let quaternary = Color.white.opacity(0.18)

    static let card = Color.white.opacity(0.065)
    static let cardHover = Color.white.opacity(0.1)
    static let cardStroke = Color.white.opacity(0.06)
    static let control = Color.white.opacity(0.1)
    static let controlHover = Color.white.opacity(0.17)

    static let accent = Color(red: 0.38, green: 0.64, blue: 1.0)
    static let green = Color(red: 0.30, green: 0.85, blue: 0.45)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.22)
    static let red = Color(red: 1.0, green: 0.36, blue: 0.34)
    static let yellow = Color(red: 1.0, green: 0.84, blue: 0.27)

    static let cardRadius: CGFloat = 16
    static let smallRadius: CGFloat = 10
}

extension Font {
    /// Rounded system font, the house style inside the notch.
    static func notch(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}
