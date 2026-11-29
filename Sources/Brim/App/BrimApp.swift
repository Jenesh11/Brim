import AppKit

@main
enum BrimMain {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--diagnostics") {
            Diagnostics.run()
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // A menu-bar utility: no Dock icon, no app menu.
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var env: AppEnvironment?
    private let launchedAt = Date()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = AppEnvironment()
        self.env = env
        env.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        env?.stop()
    }

    /// Opening Brim again (from Finder or Spotlight) shows Settings, since there's no
    /// window otherwise.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Ignore the reopen event some launch paths deliver right at startup.
        guard Date().timeIntervalSince(launchedAt) > 2 else { return false }
        env?.showSettings()
        return false
    }
}
