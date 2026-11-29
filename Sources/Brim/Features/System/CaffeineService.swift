import Foundation
import IOKit.pwr_mgt
import Observation

/// Keeps the Mac awake with power assertions, like `caffeinate`: the system never
/// idles to sleep and, unless asked otherwise, the display stays on too. Optionally for
/// a set time, after which the Mac may sleep again.
@MainActor
@Observable
final class CaffeineService {
    enum Duration: Int, CaseIterable, Identifiable {
        case indefinitely = 0
        case fifteenMinutes = 15
        case thirtyMinutes = 30
        case oneHour = 60
        case twoHours = 120
        case fiveHours = 300

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .indefinitely: "Indefinitely"
            case .fifteenMinutes: "15 Minutes"
            case .thirtyMinutes: "30 Minutes"
            case .oneHour: "1 Hour"
            case .twoHours: "2 Hours"
            case .fiveHours: "5 Hours"
            }
        }
    }

    private(set) var isActive = false
    /// When a timed session ends; nil while it runs indefinitely.
    private(set) var endsAt: Date?
    /// Whether the display is kept on as well as the system.
    private(set) var keepsDisplayOn = true

    @ObservationIgnored private var systemAssertion = IOPMAssertionID(0)
    @ObservationIgnored private var displayAssertion = IOPMAssertionID(0)
    @ObservationIgnored private var timer: Timer?
    /// Called when Caffeine turns on or off, for the notch HUD.
    @ObservationIgnored var onChange: ((Bool) -> Void)?

    func toggle() {
        isActive ? stop() : start()
    }

    func start(for duration: Duration = .indefinitely, keepDisplayOn: Bool = true) {
        stop(notify: false)
        guard let system = Self.assert(kIOPMAssertionTypePreventUserIdleSystemSleep, "Brim is keeping your Mac awake") else { return }
        systemAssertion = system
        if keepDisplayOn {
            displayAssertion = Self.assert(kIOPMAssertionTypePreventUserIdleDisplaySleep, "Brim is keeping the display on") ?? 0
        }
        keepsDisplayOn = keepDisplayOn
        isActive = true
        if duration != .indefinitely {
            let end = Date().addingTimeInterval(TimeInterval(duration.rawValue * 60))
            endsAt = end
            timer = Timer.scheduledTimer(withTimeInterval: end.timeIntervalSinceNow, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            }
        }
        onChange?(true)
    }

    func stop() {
        stop(notify: true)
    }

    private func stop(notify: Bool) {
        let wasActive = isActive
        timer?.invalidate()
        timer = nil
        for id in [systemAssertion, displayAssertion] where id != 0 {
            IOPMAssertionRelease(id)
        }
        systemAssertion = 0
        displayAssertion = 0
        endsAt = nil
        isActive = false
        if notify, wasActive { onChange?(false) }
    }

    /// "Until 4:30 PM", "On", or "Off".
    var statusText: String {
        guard isActive else { return "Off" }
        guard let endsAt else { return keepsDisplayOn ? "Awake" : "Mac awake" }
        return "Until " + endsAt.formatted(date: .omitted, time: .shortened)
    }

    private static func assert(_ type: String, _ reason: String) -> IOPMAssertionID? {
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id)
        return result == kIOReturnSuccess ? id : nil
    }
}
