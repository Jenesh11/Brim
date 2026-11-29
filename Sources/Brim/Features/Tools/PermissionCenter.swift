import AppKit
import ApplicationServices
import AVFoundation
import CoreLocation
import EventKit
import Observation

/// Every permission Brim can use, its status, and how to ask for it. Drives the
/// "Suggestions" list in Settings › General.
///
/// Screen Recording, Accessibility and Full Disk Access are remembered by macOS against
/// the app's code signature. When a grant was made for an older build, System Settings
/// still shows Brim switched on, but the running copy doesn't match it and gets nothing —
/// switching it off and on again doesn't help. So asking again first clears Brim's stale
/// entry, then asks afresh, then watches until the new grant lands.
@MainActor
@Observable
final class PermissionCenter {
    enum Kind: String, CaseIterable, Identifiable {
        case calendar
        case location
        case camera
        case microphone
        case screenRecording
        case accessibility
        case fullDiskAccess

        var id: String { rawValue }

        var title: String {
            switch self {
            case .calendar: "Calendar"
            case .location: "Location"
            case .camera: "Camera"
            case .microphone: "Microphone"
            case .screenRecording: "Screen Recording"
            case .accessibility: "Accessibility"
            case .fullDiskAccess: "Full Disk Access"
            }
        }

        var reason: String {
            switch self {
            case .calendar: "Up Next on Home shows your next events"
            case .location: "Weather on Home uses your approximate location"
            case .camera: "The camera mirror on Home"
            case .microphone: "Identify Song listens for a few seconds"
            case .screenRecording: "Capture Text, screenshots and screen recordings"
            case .accessibility: "Live notifications, typing emoji, Terminal keys and Clean Keyboard"
            case .fullDiskAccess: "Notification history and app names for every notification"
            }
        }

        var symbol: String {
            switch self {
            case .calendar: "calendar"
            case .location: "location.fill"
            case .camera: "camera.fill"
            case .microphone: "mic.fill"
            case .screenRecording: "rectangle.dashed.badge.record"
            case .accessibility: "accessibility"
            case .fullDiskAccess: "lock.doc.fill"
            }
        }

        var settingsAnchor: String {
            switch self {
            case .calendar: "Privacy_Calendars"
            case .location: "Privacy_LocationServices"
            case .camera: "Privacy_Camera"
            case .microphone: "Privacy_Microphone"
            case .screenRecording: "Privacy_ScreenCapture"
            case .accessibility: "Privacy_Accessibility"
            case .fullDiskAccess: "Privacy_AllFiles"
            }
        }

        /// The TCC service, for the permissions macOS ties to the code signature.
        var tccService: String? {
            switch self {
            case .screenRecording: "ScreenCapture"
            case .accessibility: "Accessibility"
            case .fullDiskAccess: "SystemPolicyAllFiles"
            default: nil
            }
        }
    }

    enum Status {
        case granted
        case notAsked
        case denied
        /// Allowed in System Settings, but macOS only hands it over to a fresh launch.
        case needsRelaunch
    }

    private(set) var statuses: [Kind: Status] = [:]
    /// The permission Brim is waiting on while you switch it on in System Settings.
    private(set) var waitingFor: Kind?

    @ObservationIgnored private var watchTimer: Timer?
    @ObservationIgnored private var watchDeadline = Date.distantPast
    /// Called once a permission Brim asked for comes through.
    @ObservationIgnored var onGranted: ((Kind) -> Void)?

    func refresh() {
        var result: [Kind: Status] = [:]
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .writeOnly: result[.calendar] = .granted
        case .notDetermined: result[.calendar] = .notAsked
        default: result[.calendar] = .denied
        }
        switch CLLocationManager().authorizationStatus {
        case .authorized, .authorizedAlways: result[.location] = .granted
        case .notDetermined: result[.location] = .notAsked
        default: result[.location] = .denied
        }
        result[.camera] = Self.avStatus(.video)
        result[.microphone] = Self.avStatus(.audio)
        result[.screenRecording] = Self.screenRecordingStatus()
        result[.accessibility] = AXIsProcessTrusted() ? .granted : .notAsked
        result[.fullDiskAccess] = Self.hasFullDiskAccess() ? .granted : .notAsked
        if result != statuses { statuses = result }
    }

    func status(_ kind: Kind) -> Status { statuses[kind] ?? .notAsked }

    /// Asks the system, or opens the right pane of System Settings once it's been denied.
    func request(_ kind: Kind) {
        if status(kind) == .needsRelaunch {
            AppRelauncher.relaunch()
            return
        }
        if kind.tccService != nil {
            requestSignatureBound(kind)
            return
        }
        if status(kind) == .denied {
            openSettings(kind)
            return
        }
        switch kind {
        case .calendar:
            Task {
                _ = try? await EKEventStore().requestFullAccessToEvents()
                refresh()
            }
        case .location:
            // The weather service owns the location manager and asks on our behalf.
            openSettings(kind)
        case .camera:
            AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async { self.refresh() } }
        case .microphone:
            AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { self.refresh() } }
        case .screenRecording, .accessibility, .fullDiskAccess:
            break
        }
    }

    func openSettings(_ kind: Kind) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(kind.settingsAnchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Screen Recording, Accessibility, Full Disk Access

    private func requestSignatureBound(_ kind: Kind) {
        refresh()
        guard status(kind) != .granted else { return }
        // Forget a grant made for another build of Brim, so this one can be added.
        if let service = kind.tccService { Self.resetGrant(service) }
        switch kind {
        case .screenRecording:
            // Puts Brim in the list (switched off) and shows macOS's own prompt.
            _ = CGRequestScreenCaptureAccess()
        case .accessibility:
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        default:
            break
        }
        // Full Disk Access has no prompt; macOS's prompts for the others come with an
        // "Open System Settings" button, but go straight there too in case it's hidden.
        let delay = kind == .fullDiskAccess ? 0 : 1.2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.status(kind) != .granted, self.status(kind) != .needsRelaunch else { return }
            self.openSettings(kind)
        }
        watch(kind)
    }

    /// Checks every second, for a few minutes, until the permission comes through.
    private func watch(_ kind: Kind) {
        waitingFor = kind
        watchDeadline = Date().addingTimeInterval(180)
        watchTimer?.invalidate()
        watchTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh()
                let status = self.status(kind)
                if status == .granted || status == .needsRelaunch {
                    self.stopWatching()
                    self.onGranted?(kind)
                } else if Date() > self.watchDeadline {
                    self.stopWatching()
                }
            }
        }
    }

    private func stopWatching() {
        watchTimer?.invalidate()
        watchTimer = nil
        waitingFor = nil
    }

    private static func resetGrant(_ service: String) {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = ["reset", service, bundleID]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
            Log.app.info("Reset \(service, privacy: .public) for \(bundleID, privacy: .public): \(task.terminationStatus)")
        } catch {
            Log.app.error("tccutil failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// macOS only grants Screen Recording to a process at launch, so after you switch it
    /// on the preflight check stays false until Brim restarts. Other apps' window titles
    /// become readable straight away, though, which tells the two cases apart.
    private static func screenRecordingStatus() -> Status {
        if CGPreflightScreenCaptureAccess() { return .granted }
        return canReadOtherWindowTitles() ? .needsRelaunch : .notAsked
    }

    private static func canReadOtherWindowTitles() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let me = ProcessInfo.processInfo.processIdentifier
        for window in windows {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != me else { continue }
            let owner = window[kCGWindowOwnerName as String] as? String ?? ""
            if owner == "Dock" || owner == "Window Server" || owner == "WindowServer" || owner == "Control Center" { continue }
            if let name = window[kCGWindowName as String] as? String, !name.isEmpty { return true }
        }
        return false
    }

    /// Full Disk Access is the only way into macOS's notification list, so trying to open
    /// it answers the question directly.
    static func hasFullDiskAccess() -> Bool {
        let descriptor = open(NotificationsService.databaseURL.path, O_RDONLY)
        if descriptor >= 0 {
            close(descriptor)
            return true
        }
        if errno == ENOENT {
            // No notification store yet: try another protected place instead.
            let safari = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari").path
            return (try? FileManager.default.contentsOfDirectory(atPath: safari)) != nil
        }
        return false
    }

    private static func avStatus(_ type: AVMediaType) -> Status {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }
}

/// Quits Brim and opens it again, once this process has gone.
@MainActor
enum AppRelauncher {
    /// Set by the updater, so a relaunch also installs an update that's ready.
    static var takeOver: (() -> Bool)?

    static func relaunch(_ bundle: URL = Bundle.main.bundleURL) {
        if takeOver?() == true {
            NSApp.terminate(nil)
            return
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open \"$1\""
        guard DetachedProcess.spawn("/bin/sh", ["-c", script, "relaunch", bundle.path]) else { return }
        NSApp.terminate(nil)
    }
}
