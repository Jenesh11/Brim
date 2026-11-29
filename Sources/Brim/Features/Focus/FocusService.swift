import AppKit
import Observation
import SwiftUI

/// Focus modes, switched through Shortcuts.
///
/// macOS has no public API to change Focus, so each mode is toggled by a shortcut the
/// user creates once ("Toggle Do Not Disturb", with the Set Focus action). The modes
/// and which one is on are read from the Focus database when Brim has Full Disk Access,
/// and otherwise tracked from Brim's own switches.
@MainActor
@Observable
final class FocusService {
    struct Mode: Identifiable, Equatable {
        let id: String
        let name: String
        let symbol: String
        let color: Color

        var shortcutName: String { "Toggle \(name)" }
    }

    private(set) var modes: [Mode] = FocusService.fallbackModes
    private(set) var activeID: String?
    private(set) var shortcutNames: Set<String> = []
    private(set) var canReadState = false
    private(set) var busyID: String?

    @ObservationIgnored private var timer: Timer?

    private static var dbFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB")
    }

    static let fallbackModes: [Mode] = [
        Mode(id: "com.apple.donotdisturb.mode.default", name: "Do Not Disturb", symbol: "moon.fill", color: Color(nsColor: .systemIndigo)),
        Mode(id: "com.apple.focus.reduce-interruptions", name: "Reduce Interruptions", symbol: "moon.stars.fill", color: Color(nsColor: .systemPurple)),
        Mode(id: "com.apple.sleep.sleep-mode", name: "Sleep", symbol: "bed.double.fill", color: Color(nsColor: .systemTeal)),
        Mode(id: "com.apple.focus.work", name: "Work", symbol: "briefcase.fill", color: Color(nsColor: .systemCyan)),
        Mode(id: "com.apple.focus.personal-time", name: "Personal", symbol: "person.fill", color: Color(nsColor: .systemPurple)),
    ]

    /// Reads modes and state while the Focus tab is on screen.
    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readActive() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        readModes()
        readActive()
        Task {
            let result = await Shell.run("/usr/bin/shortcuts", ["list"], timeout: 8)
            if result.status == 0 {
                shortcutNames = Set(result.output.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) })
            }
        }
    }

    func isSetUp(_ mode: Mode) -> Bool {
        shortcutNames.contains(mode.shortcutName)
    }

    func toggle(_ mode: Mode) {
        guard isSetUp(mode), busyID == nil else { return }
        busyID = mode.id
        let turningOn = activeID != mode.id
        Task {
            let result = await Shell.run("/usr/bin/shortcuts", ["run", mode.shortcutName], timeout: 15)
            busyID = nil
            guard result.status == 0 else { return }
            if canReadState {
                try? await Task.sleep(nanoseconds: 600_000_000)
                readActive()
            } else {
                activeID = turningOn ? mode.id : nil
            }
        }
    }

    func openFocusSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openShortcuts() {
        if let url = URL(string: "shortcuts://create-shortcut") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Database

    private func readModes() {
        let url = Self.dbFolder.appendingPathComponent("ModeConfigurations.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["data"] as? [[String: Any]])?.first,
              let configurations = first["modeConfigurations"] as? [String: Any]
        else { return }
        var result: [Mode] = []
        for (identifier, value) in configurations {
            guard let entry = value as? [String: Any], let mode = entry["mode"] as? [String: Any],
                  let name = mode["name"] as? String
            else { continue }
            let symbol = mode["symbolImageName"] as? String ?? "moon.fill"
            let color = Self.color(named: mode["tintColorName"] as? String)
            result.append(Mode(id: identifier, name: name, symbol: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil ? symbol : "moon.fill", color: color))
        }
        guard !result.isEmpty else { return }
        let order = Self.fallbackModes.map(\.id)
        modes = result.sorted { lhs, rhs in
            let l = order.firstIndex(of: lhs.id) ?? Int.max
            let r = order.firstIndex(of: rhs.id) ?? Int.max
            return l == r ? lhs.name < rhs.name : l < r
        }
        canReadState = true
    }

    private func readActive() {
        let url = Self.dbFolder.appendingPathComponent("Assertions.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        canReadState = true
        let records = ((json["data"] as? [[String: Any]])?.first?["storeAssertionRecords"] as? [[String: Any]]) ?? []
        let identifier = records.compactMap { ($0["assertionDetails"] as? [String: Any])?["assertionDetailsModeIdentifier"] as? String }.last
        if identifier != activeID { activeID = identifier }
    }

    private static func color(named name: String?) -> Color {
        switch name {
        case "systemIndigoColor": Color(nsColor: .systemIndigo)
        case "systemPurpleColor": Color(nsColor: .systemPurple)
        case "systemBlueColor": Color(nsColor: .systemBlue)
        case "systemTealColor": Color(nsColor: .systemTeal)
        case "systemCyanColor": Color(nsColor: .systemCyan)
        case "systemMintColor": Color(nsColor: .systemMint)
        case "systemGreenColor": Color(nsColor: .systemGreen)
        case "systemYellowColor": Color(nsColor: .systemYellow)
        case "systemOrangeColor": Color(nsColor: .systemOrange)
        case "systemRedColor": Color(nsColor: .systemRed)
        case "systemPinkColor": Color(nsColor: .systemPink)
        case "systemBrownColor": Color(nsColor: .systemBrown)
        default: Color(nsColor: .systemIndigo)
        }
    }
}
