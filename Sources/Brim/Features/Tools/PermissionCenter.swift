import AppKit
import ApplicationServices
import AVFoundation
import CoreLocation
import EventKit
import Observation

/// Every permission Brim can use, its status, and how to ask for it. Drives the
/// "Suggestions" list in Settings › General.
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

        var id: String { rawValue }

        var title: String {
            switch self {
            case .calendar: "Calendar"
            case .location: "Location"
            case .camera: "Camera"
            case .microphone: "Microphone"
            case .screenRecording: "Screen Recording"
            case .accessibility: "Accessibility"
            }
        }

        var reason: String {
            switch self {
            case .calendar: "Up Next on Home shows your next events"
            case .location: "Weather on Home uses your approximate location"
            case .camera: "The camera mirror on Home"
            case .microphone: "Identify Song listens for a few seconds"
            case .screenRecording: "Capture Text and screen recordings"
            case .accessibility: "Clean Keyboard pauses key presses"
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
            }
        }
    }

    enum Status {
        case granted
        case notAsked
        case denied
    }

    private(set) var statuses: [Kind: Status] = [:]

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
        result[.screenRecording] = CGPreflightScreenCaptureAccess() ? .granted : .notAsked
        result[.accessibility] = AXIsProcessTrusted() ? .granted : .notAsked
        statuses = result
    }

    func status(_ kind: Kind) -> Status { statuses[kind] ?? .notAsked }

    /// Asks the system, or opens the right pane of System Settings once it's been denied.
    func request(_ kind: Kind) {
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
        case .screenRecording:
            if !CGRequestScreenCaptureAccess() { openSettings(kind) }
        case .accessibility:
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
    }

    func openSettings(_ kind: Kind) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(kind.settingsAnchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func avStatus(_ type: AVMediaType) -> Status {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }
}
