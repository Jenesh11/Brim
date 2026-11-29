import Foundation
import IOKit.ps
import Observation

enum BatteryEvent {
    case pluggedIn(level: Int, charging: Bool)
    case unplugged(level: Int)
    case low(level: Int)
    case full
}

/// Battery level and power state, updated by IOKit power-source notifications (no polling).
@MainActor
@Observable
final class BatteryService {
    private(set) var hasBattery = false
    private(set) var level = 100
    private(set) var isCharging = false
    private(set) var isPluggedIn = true
    /// Minutes until empty (on battery) or full (charging), when macOS has an estimate.
    private(set) var minutesRemaining: Int?
    private(set) var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    @ObservationIgnored var onEvent: ((BatteryEvent) -> Void)?

    @ObservationIgnored private var runLoopSource: CFRunLoopSource?
    @ObservationIgnored private var alertedLowLevels: Set<Int> = []
    @ObservationIgnored private var alertedFull = false
    @ObservationIgnored private var lowPowerObserver: NSObjectProtocol?

    func start() {
        guard runLoopSource == nil else { return }
        refresh(notify: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { service.refresh(notify: true) }
        }, context)?.takeRetainedValue()
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
    }

    func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode) }
        runLoopSource = nil
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
    }

    /// SF Symbol for the current state.
    var symbol: String {
        if isCharging || (isPluggedIn && level >= 100) { return "battery.100percent.bolt" }
        switch level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    var tint: String {
        if isCharging { return "green" }
        if isLowPowerMode { return "yellow" }
        return level <= 20 && !isPluggedIn ? "red" : "white"
    }

    private func refresh(notify: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return }

        let wasPluggedIn = isPluggedIn
        var found = false
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
            else { continue }
            found = true
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(1, description[kIOPSMaxCapacityKey] as? Int ?? 100)
            level = Int((Double(current) / Double(maximum) * 100).rounded())
            isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            isPluggedIn = (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let key = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = description[key] as? Int ?? -1
            minutesRemaining = minutes > 0 ? minutes : nil
        }
        hasBattery = found
        guard found, notify else { return }

        if isPluggedIn != wasPluggedIn {
            if isPluggedIn {
                onEvent?(.pluggedIn(level: level, charging: isCharging))
            } else {
                onEvent?(.unplugged(level: level))
            }
            alertedFull = false
        }
        if !isPluggedIn {
            for threshold in [20, 10, 5] where level <= threshold && !alertedLowLevels.contains(threshold) {
                alertedLowLevels.insert(threshold)
                onEvent?(.low(level: level))
                break
            }
        } else {
            alertedLowLevels.removeAll()
            if level >= 100, !alertedFull {
                alertedFull = true
                onEvent?(.full)
            }
        }
    }
}
