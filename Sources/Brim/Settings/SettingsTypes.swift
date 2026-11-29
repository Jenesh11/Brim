import CoreGraphics
import Foundation
import SwiftUI

/// The tabs of the open notch.
enum NotchTab: String, CaseIterable, Identifiable, Codable {
    case home
    case nowPlaying
    case timer
    case shelf
    case clipboard
    case controls
    case calendar
    case reminders
    case todo
    case notes
    case focus
    case calculator
    case emoji
    case quickSearch
    case translate
    case launcher
    case terminal
    case prompter
    case aiUsage
    case apps
    case notifications

    var id: String { rawValue }

    /// Tabs shown in the tab bar on a fresh install. Every other tab starts in the
    /// all-tabs grid, one click away, so the header never overflows.
    static let barDefaults: Set<NotchTab> = [.home, .nowPlaying, .timer, .shelf, .clipboard, .controls]

    var title: String {
        switch self {
        case .home: "Home"
        case .nowPlaying: "Now Playing"
        case .timer: "Timer"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .controls: "Quick Settings"
        case .calendar: "Calendar"
        case .reminders: "Reminders"
        case .todo: "To-Do"
        case .notes: "Notes"
        case .focus: "Focus"
        case .calculator: "Calculator"
        case .emoji: "Emoji"
        case .quickSearch: "Quick Search"
        case .translate: "Translate"
        case .launcher: "Launcher"
        case .terminal: "Terminal"
        case .prompter: "Teleprompter"
        case .aiUsage: "AI Usage"
        case .apps: "Apps & Updates"
        case .notifications: "Notifications"
        }
    }

    /// A shorter name for the tab grid.
    var shortTitle: String {
        switch self {
        case .controls: "Controls"
        case .quickSearch: "Search"
        case .prompter: "Prompter"
        case .apps: "Apps"
        case .notifications: "Alerts"
        case .nowPlaying: "Music"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .nowPlaying: "music.note"
        case .timer: "timer"
        case .shelf: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .controls: "switch.2"
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .todo: "checkmark.circle"
        case .notes: "square.and.pencil"
        case .focus: "moon.fill"
        case .calculator: "plus.forwardslash.minus"
        case .emoji: "face.smiling"
        case .quickSearch: "magnifyingglass"
        case .translate: "character.bubble"
        case .launcher: "square.grid.3x3.fill"
        case .terminal: "apple.terminal"
        case .prompter: "text.alignleft"
        case .aiUsage: "sparkles"
        case .apps: "arrow.down.app"
        case .notifications: "bell.badge.fill"
        }
    }

    var tint: Color {
        switch self {
        case .home: Color(red: 0.38, green: 0.64, blue: 1.0)
        case .nowPlaying: Color(red: 1.0, green: 0.36, blue: 0.45)
        case .timer: Color(red: 1.0, green: 0.62, blue: 0.22)
        case .shelf: Color(red: 0.35, green: 0.8, blue: 0.85)
        case .clipboard: Color(red: 0.72, green: 0.55, blue: 1.0)
        case .controls: Color(white: 0.75)
        case .calendar: Color(red: 1.0, green: 0.36, blue: 0.34)
        case .reminders: Color(red: 1.0, green: 0.62, blue: 0.22)
        case .todo: Color(red: 0.30, green: 0.85, blue: 0.45)
        case .notes: Color(red: 1.0, green: 0.84, blue: 0.27)
        case .focus: Color(red: 0.62, green: 0.48, blue: 1.0)
        case .calculator: Color(red: 1.0, green: 0.58, blue: 0.0)
        case .emoji: Color(red: 1.0, green: 0.8, blue: 0.2)
        case .quickSearch: Color(red: 0.38, green: 0.64, blue: 1.0)
        case .translate: Color(red: 0.25, green: 0.6, blue: 1.0)
        case .launcher: Color(red: 0.45, green: 0.85, blue: 0.75)
        case .terminal: Color(white: 0.85)
        case .prompter: Color(red: 0.95, green: 0.45, blue: 0.75)
        case .aiUsage: Color(red: 0.85, green: 0.55, blue: 0.35)
        case .apps: Color(red: 0.25, green: 0.6, blue: 1.0)
        case .notifications: Color(red: 1.0, green: 0.36, blue: 0.34)
        }
    }

    var summary: String {
        switch self {
        case .home: "What's playing, today's events and your Mac at a glance"
        case .nowPlaying: "Full player with scrubbing and volume"
        case .timer: "Countdown, stopwatch and Pomodoro focus sessions"
        case .shelf: "Drop files on the notch and drag them out later"
        case .clipboard: "Searchable history of everything you copy"
        case .controls: "One-tap switches for Caffeine, mute, Dark Mode and more"
        case .calendar: "A month at a glance, today's events and quick add"
        case .reminders: "Your Reminders, with natural-language dates"
        case .todo: "A quick private to-do list that lives in the notch"
        case .notes: "Jot something down and save it to Notes"
        case .focus: "Switch Focus modes with one click"
        case .calculator: "Maths, percentages, units and currencies as you type"
        case .emoji: "Search every emoji and copy it in one click"
        case .quickSearch: "Search Google, DuckDuckGo, GitHub and more"
        case .translate: "On-device translation between dozens of languages"
        case .launcher: "Your favourite apps, one click away"
        case .terminal: "A shell right under the notch"
        case .prompter: "Read scripts right under your camera"
        case .aiUsage: "Claude Code and Codex usage from local logs"
        case .apps: "App updates, installed apps and a cache cleaner"
        case .notifications: "Recent notifications from your apps"
        }
    }

    /// Extra height the open notch grows by for tabs that need more room.
    var extraHeight: CGFloat {
        switch self {
        case .calendar: 56
        case .aiUsage: 44
        case .terminal, .apps, .notifications, .notes, .prompter: 24
        case .emoji, .launcher: 12
        default: 0
        }
    }

    static var maxExtraHeight: CGFloat { allCases.map(\.extraHeight).max() ?? 0 }

    /// Groups in the all-tabs grid.
    enum Category: String, CaseIterable {
        case essentials = "Essentials"
        case productivity = "Productivity"
        case utilities = "Utilities"
        case system = "System"
    }

    var category: Category {
        switch self {
        case .home, .nowPlaying, .timer, .shelf, .clipboard, .controls: .essentials
        case .calendar, .reminders, .todo, .notes, .focus, .prompter: .productivity
        case .calculator, .emoji, .quickSearch, .translate, .launcher: .utilities
        case .terminal, .aiUsage, .apps, .notifications: .system
        }
    }

    /// Tabs with a text field that should take the keyboard as soon as they open.
    var wantsKeyboard: Bool {
        switch self {
        case .calculator, .quickSearch, .terminal, .translate, .emoji: true
        default: false
        }
    }
}

/// What the notch is made of.
enum NotchMaterial: String, CaseIterable, Identifiable {
    case black
    case liquidGlass
    case clearGlass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .black: "Black"
        case .liquidGlass: "Liquid Glass"
        case .clearGlass: "Clear Glass"
        }
    }

    var subtitle: String {
        switch self {
        case .black: "Solid black that blends with the camera housing — the classic notch"
        case .liquidGlass: "Frosted, refractive glass that picks up the colours behind it"
        case .clearGlass: "Barely-there glass — the most transparent look"
        }
    }

    var isGlass: Bool { self != .black }
}

/// How the lock-screen wallpaper is drawn while music plays.
enum LockWallpaperStyle: String, CaseIterable, Identifiable {
    case off
    case blurred
    case artwork

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .blurred: "Blurred"
        case .artwork: "Album Art"
        }
    }
}

/// How the notch moves. Every profile is a spring; they differ in speed and bounce.
enum MotionProfile: String, CaseIterable, Identifiable {
    case snappy
    case calm
    case bouncy
    case gentle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .snappy: "Snappy"
        case .calm: "Calm"
        case .bouncy: "Bouncy"
        case .gentle: "Gentle"
        }
    }

    var subtitle: String {
        switch self {
        case .snappy: "Quick and precise, with almost no overshoot"
        case .calm: "Smooth and settled — the default"
        case .bouncy: "Playful, with a soft overshoot like Dynamic Island"
        case .gentle: "Slow, floaty and relaxed"
        }
    }
}

/// Size of the open notch.
enum PanelSize: String, CaseIterable, Identifiable {
    case compact
    case regular
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "Compact"
        case .regular: "Regular"
        case .large: "Large"
        }
    }

    /// Body size of the open notch, excluding the flared top corners.
    var bodySize: CGSize {
        switch self {
        case .compact: CGSize(width: 760, height: 222)
        case .regular: CGSize(width: 840, height: 246)
        case .large: CGSize(width: 940, height: 280)
        }
    }
}

/// Cards on the Home tab.
enum HomeCard: String, CaseIterable, Identifiable, Codable {
    case nowPlaying
    case weather
    case camera
    case upNext
    case device
    case timer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .weather: "Weather"
        case .camera: "Camera"
        case .upNext: "Up Next"
        case .device: "Battery & System"
        case .timer: "Timer"
        }
    }

    var symbol: String {
        switch self {
        case .nowPlaying: "music.note"
        case .weather: "cloud.sun.fill"
        case .camera: "camera.fill"
        case .upNext: "calendar"
        case .device: "battery.75percent"
        case .timer: "timer"
        }
    }

    var summary: String {
        switch self {
        case .nowPlaying: "Artwork, progress, transport and volume"
        case .weather: "Conditions, today's high and low, and the days ahead"
        case .camera: "A mirror — tap to look at yourself before a call"
        case .upNext: "Your next events today"
        case .device: "Battery, CPU and memory"
        case .timer: "Start a timer or see the one running"
        }
    }

    static let defaultOrder: [HomeCard] = [.nowPlaying, .weather, .camera, .upNext, .device, .timer]
    static let maximumVisible = 4
}

enum WeatherUnit: String, CaseIterable, Identifiable {
    case celsius
    case fahrenheit

    var id: String { rawValue }
    var symbol: String { self == .celsius ? "°C" : "°F" }

    static var localeDefault: WeatherUnit {
        Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    }
}

enum TimeFormat: String, CaseIterable, Identifiable {
    case system
    case twelveHour
    case twentyFourHour

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .twelveHour: "12-Hour"
        case .twentyFourHour: "24-Hour"
        }
    }

    func string(from date: Date) -> String {
        switch self {
        case .system:
            return date.formatted(date: .omitted, time: .shortened)
        case .twelveHour:
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            return formatter.string(from: date)
        case .twentyFourHour:
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: date)
        }
    }
}

/// Which display shows the notch.
enum DisplayChoice: String, CaseIterable, Identifiable {
    case builtIn
    case primary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .builtIn: "Built-in display"
        case .primary: "Display with the menu bar"
        }
    }
}

/// Switches in the Quick Settings tab.
enum QuickToggle: String, CaseIterable, Identifiable, Codable {
    case caffeine
    case muteSound
    case muteMic
    case darkMode
    case screenshot
    case colorPicker
    case clipboardCapture
    case lockScreen
    case displaySleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .caffeine: "Caffeine"
        case .muteSound: "Sound"
        case .muteMic: "Microphone"
        case .darkMode: "Dark Mode"
        case .screenshot: "Screenshot"
        case .colorPicker: "Color Picker"
        case .clipboardCapture: "Clipboard"
        case .lockScreen: "Lock Screen"
        case .displaySleep: "Display Off"
        }
    }

    var summary: String {
        switch self {
        case .caffeine: "Keep your Mac awake"
        case .muteSound: "Mute or unmute the speakers"
        case .muteMic: "Mute or unmute the microphone"
        case .darkMode: "Switch between light and dark"
        case .screenshot: "Open the screenshot toolbar"
        case .colorPicker: "Pick a colour anywhere and copy its hex"
        case .clipboardCapture: "Pause or resume clipboard history"
        case .lockScreen: "Lock your Mac now"
        case .displaySleep: "Turn the display off"
        }
    }

    static let defaultOrder: [QuickToggle] = [
        .caffeine, .muteSound, .muteMic, .darkMode,
        .screenshot, .colorPicker, .clipboardCapture, .lockScreen, .displaySleep,
    ]
}
