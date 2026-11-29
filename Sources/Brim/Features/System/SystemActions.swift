import AppKit
import Observation

/// One-shot system actions behind Quick Settings and the notch menu.
@MainActor
@Observable
final class SystemActions {
    private(set) var isDarkMode = SystemActions.readDarkMode()
    @ObservationIgnored private var themeObserver: NSObjectProtocol?

    func start() {
        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isDarkMode = SystemActions.readDarkMode() }
        }
    }

    /// Locks the session immediately, exactly like the Apple menu's Lock Screen.
    func lockScreen() {
        typealias LockFunction = @convention(c) () -> Int32
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
           let symbol = dlsym(handle, "SACLockScreenImmediate") {
            _ = unsafeBitCast(symbol, to: LockFunction.self)()
            return
        }
        // Fallback when the private framework moves: sleeping the display locks the Mac
        // if "Require password after screen saver begins or display is turned off" is on.
        sleepDisplay()
    }

    func sleepDisplay() {
        run("/usr/bin/pmset", ["displaysleepnow"])
    }

    func openScreenshotToolbar() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func toggleDarkMode() {
        let script = """
        tell application id "com.apple.systemevents"
            tell appearance preferences to set dark mode to not dark mode
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&error)
            if let error { Log.app.error("Dark Mode toggle failed: \(error, privacy: .public)") }
        }
        isDarkMode.toggle()
    }

    /// Shows the system colour loupe and copies the picked colour as a hex string.
    func pickColor(completion: @escaping (String) -> Void) {
        NSColorSampler().show { color in
            guard let color else { return }
            let hex = color.hexString
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            DispatchQueue.main.async { completion(hex) }
        }
    }

    private func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }

    private static func readDarkMode() -> Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
    }
}
