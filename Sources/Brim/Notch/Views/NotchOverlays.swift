import BrimCore
import SwiftUI

/// The rounded dark card every popover sits on.
private struct PopoverCard: ViewModifier {
    var padding: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(white: 0.115))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
            }
    }
}

/// Tracks the pointer over a hover popover so it stays open while being used.
private struct PopoverHover: ViewModifier {
    let overlay: NotchModel.Overlay
    @Environment(NotchModel.self) private var model

    func body(content: Content) -> some View {
        content.onHover { inside in
            model.isPopoverHovered = inside
            guard !inside else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                if model.overlay == overlay, !model.isPopoverHovered, !model.isPopoverAnchorHovered { model.showOverlay(nil) }
            }
        }
        .onDisappear { model.isPopoverHovered = false }
    }
}

// MARK: - Battery

struct BatteryFlyout: View {
    @Environment(BatteryService.self) private var battery
    @Environment(AppSettings.self) private var settings
    @State private var details = BatteryDetails(deviceName: "")

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: battery.isCharging ? "bolt.fill" : (battery.isPluggedIn ? "powerplug.portrait.fill" : "battery.75percent"))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(battery.tintColor)
                .frame(width: 18)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(details.deviceName.isEmpty ? "This Mac" : details.deviceName)
                        .font(.notch(12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Spacer(minLength: 6)
                    LevelBar(value: Double(battery.level) / 100, tint: battery.tintColor == .white ? Theme.green : battery.tintColor, height: 5)
                        .frame(width: 54)
                    Text("\(battery.level)%")
                        .font(.notch(12, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                Text(detailLine)
                    .font(.notch(10.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                if let status = statusLine {
                    Text(status)
                        .font(.notch(10.5))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
        .modifier(PopoverCard())
        .modifier(PopoverHover(overlay: .battery))
        .onAppear { details = BatteryDetails.read() }
    }

    private var detailLine: String {
        var parts: [String] = []
        if let health = details.healthPercent { parts.append("Health \(health)%") }
        if let cycles = details.cycleCount { parts.append("\(cycles) cycles") }
        if let temperature = details.temperature {
            let value = settings.weatherUnit == .celsius ? temperature : temperature * 9 / 5 + 32
            parts.append("\(Int(value.rounded()))\(settings.weatherUnit.symbol)")
        }
        return parts.isEmpty ? "Battery" : parts.joined(separator: " · ")
    }

    private var statusLine: String? {
        var parts: [String] = []
        if battery.isCharging {
            parts.append("Charging")
        } else if battery.isPluggedIn {
            parts.append("On power")
        }
        if let watts = details.adapterWatts, battery.isPluggedIn { parts.append("\(watts) W adapter") }
        if let minutes = battery.minutesRemaining {
            let time = BrimFormat.compactDuration(Double(minutes) * 60)
            parts.append(battery.isCharging ? "full in \(time)" : "\(time) left")
        }
        if battery.isLowPowerMode { parts.append("Low Power Mode") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Volume

struct VolumeFlyout: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(AudioService.self) private var audio

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Sound").font(.notch(11, weight: .semibold)).foregroundStyle(Theme.tertiary)
                Spacer()
                Text(audio.isOutputMuted ? "Muted" : BrimFormat.percent(Double(audio.volume)))
                    .font(.notch(11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
                    .contentTransition(.numericText())
            }
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(Theme.tertiary)
                ValueSlider(value: Double(audio.isOutputMuted ? 0 : audio.volume)) { audio.setVolume(Float($0)) }
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).foregroundStyle(Theme.tertiary)
            }
            NotchMenuButton(makeMenu: { NotchMenus.outputs(env) }) {
                HStack(spacing: 6) {
                    Image(systemName: audio.outputDevices.first(where: \.isDefault)?.symbol ?? "speaker.wave.2")
                        .font(.system(size: 11, weight: .semibold))
                    Text(audio.outputDeviceName.isEmpty ? "Output" : audio.outputDeviceName)
                        .font(.notch(11, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
            }
        }
        .animation(.smooth(duration: 0.2), value: audio.volume)
        .modifier(PopoverCard())
        .modifier(PopoverHover(overlay: .volume))
    }
}

// MARK: - Stats

/// CPU, temperature, GPU, memory, every disk, network and the busiest processes.
struct StatsFlyout: View {
    @Environment(SystemStatsService.self) private var stats
    @Environment(AppSettings.self) private var settings
    var maxHeight: CGFloat

    var body: some View {
        @Bindable var stats = stats
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 8) {
                StatRow(symbol: "cpu", title: "CPU", value: BrimFormat.percent(stats.cpuUsage), fraction: stats.cpuUsage, tint: Theme.accent)
                if let temperature = stats.cpuTemperature {
                    StatRow(
                        symbol: "thermometer.medium",
                        title: "CPU Temp",
                        subtitle: stats.thermalState.label,
                        value: formatTemperature(temperature),
                        fraction: min(1, max(0, (temperature - 30) / 70)),
                        tint: temperature > 85 ? Theme.red : (temperature > 70 ? Theme.orange : Theme.green)
                    )
                }
                if let gpu = stats.gpu {
                    StatRow(symbol: "square.stack.3d.up.fill", title: "GPU", value: BrimFormat.percent(gpu), fraction: gpu, tint: Theme.orange)
                }
                StatRow(
                    symbol: "memorychip",
                    title: "Memory",
                    subtitle: "of \(BrimFormat.bytes(stats.memoryTotal))",
                    value: BrimFormat.bytes(stats.memoryUsed),
                    fraction: stats.memoryFraction,
                    tint: Theme.green
                )
                ForEach(stats.volumes) { volume in
                    StatRow(
                        symbol: "internaldrive",
                        title: volume.name,
                        subtitle: "\(BrimFormat.bytes(UInt64(max(0, volume.free)))) free of \(BrimFormat.bytes(UInt64(max(0, volume.total))))",
                        value: BrimFormat.bytes(UInt64(max(0, volume.free))),
                        fraction: volume.usedFraction,
                        tint: volume.usedFraction > 0.9 ? Theme.red : Color(red: 0.55, green: 0.6, blue: 1)
                    )
                }
                Divider().overlay(Color.white.opacity(0.08))
                NetworkRow(symbol: "arrow.down", title: "Download", value: BrimFormat.throughput(stats.downloadRate))
                NetworkRow(symbol: "arrow.up", title: "Upload", value: BrimFormat.throughput(stats.uploadRate))
                Divider().overlay(Color.white.opacity(0.08))
                HStack {
                    Label("Top Processes", systemImage: "list.bullet")
                        .font(.notch(11, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    SegmentedChips(selection: $stats.processSort)
                }
                ForEach(stats.processes) { process in
                    HStack {
                        Text(process.name)
                            .font(.notch(11, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                        Spacer()
                        Text(stats.processSort == .cpu ? BrimFormat.percent(process.cpu) : BrimFormat.bytes(process.memory))
                            .font(.notch(11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                    }
                    .transition(.opacity)
                }
            }
            .animation(.smooth(duration: 0.35), value: stats.processes)
        }
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(PopoverCard())
        .onAppear { stats.beginSampling(processes: true) }
        .onDisappear { stats.endSampling(processes: true) }
    }

    private func formatTemperature(_ celsius: Double) -> String {
        let value = settings.weatherUnit == .celsius ? celsius : celsius * 9 / 5 + 32
        return "\(Int(value.rounded()))\(settings.weatherUnit.symbol)"
    }
}

private struct StatRow: View {
    let symbol: String
    let title: String
    var subtitle: String?
    let value: String
    let fraction: Double
    let tint: Color

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.notch(11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.notch(9.5)).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            LevelBar(value: fraction, tint: tint, height: 4).frame(width: 52)
            Text(value)
                .font(.notch(11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: 48, alignment: .trailing)
                .contentTransition(.numericText())
        }
        .animation(.smooth(duration: 0.4), value: fraction)
    }
}

private struct NetworkRow: View {
    let symbol: String
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(title).font(.notch(11.5, weight: .semibold)).foregroundStyle(.white)
            Spacer()
            Text(value)
                .font(.notch(11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
        }
    }
}

private struct SegmentedChips: View {
    @Binding var selection: SystemStatsService.ProcessSort
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SystemStatsService.ProcessSort.allCases) { sort in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = sort }
                } label: {
                    Text(sort.title)
                        .font(.notch(10, weight: .semibold))
                        .foregroundStyle(selection == sort ? .black : Theme.secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 19)
                        .background {
                            if selection == sort {
                                Capsule().fill(Color.white.opacity(0.9)).matchedGeometryEffect(id: "sort", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Theme.control))
    }
}
