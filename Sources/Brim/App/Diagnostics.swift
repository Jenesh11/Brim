import AppKit
import Foundation

/// `Brim --diagnostics` prints what Brim can read on this Mac, then exits. Useful in
/// bug reports, and for checking sensors without starting the UI.
@MainActor
enum Diagnostics {
    static func run() {
        var lines: [String] = []
        lines.append("Brim \(AppInfo.version) (\(AppInfo.build)) · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")

        if let screen = NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.screens.first {
            let metrics = NotchMetrics.of(screen, settings: AppSettings())
            lines.append("Display: \(Int(screen.frame.width))×\(Int(screen.frame.height)) · notch \(metrics.hasNotch ? "\(Int(metrics.notchSize.width))×\(metrics.notchSize.height)" : "none")")
        }

        let battery = BatteryDetails.read()
        lines.append("Battery: \(battery.deviceName) · health \(battery.healthPercent.map { "\($0)%" } ?? "?") · cycles \(battery.cycleCount.map(String.init) ?? "?") · \(battery.temperature.map { String(format: "%.1f°C", $0) } ?? "?")")

        let temperature = TemperatureSensors().cpuTemperature()
        lines.append("CPU temperature: \(temperature.map { String(format: "%.1f°C", $0) } ?? "unavailable")")

        for volume in VolumeUsage.mounted() {
            lines.append("Volume: \(volume.name) · \(volume.free / 1_000_000_000) GB free of \(volume.total / 1_000_000_000) GB")
        }

        let sampler = ProcessSampler()
        _ = sampler.sample()
        Thread.sleep(forTimeInterval: 1)
        let top = sampler.sample().sorted { $0.cpu > $1.cpu }.prefix(3)
        lines.append("Top processes: " + top.map { "\($0.name) \(Int($0.cpu * 100))%" }.joined(separator: ", "))

        let audio = AudioService()
        audio.refreshOutputDevices()
        lines.append("Outputs: " + audio.outputDevices.map(\.name).joined(separator: ", "))

        lines.append("Lock screen API: \(LockScreenSpace.shared.isAvailable ? "available" : "unavailable")")
        lines.append("Media bridge: \(MediaBridgeProvider.makeIfAvailable() != nil ? "bundled" : "not bundled")")
        print(lines.joined(separator: "\n"))
    }
}
