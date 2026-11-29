import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared

/// A titled group of settings rows in the System Settings style.
struct SettingsSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).font(.headline).padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
            if let footer {
                Text(footer).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
    }
}

/// One row: title and optional explanation on the left, the control on the right.
struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

struct ToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, detail: detail) {
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

struct RowDivider: View {
    var body: some View {
        Divider().padding(.leading, 12)
    }
}

// MARK: - General

struct GeneralPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PermissionCenter.self) private var permissions
    @Environment(ActivityCenter.self) private var activities
    @Environment(WeatherService.self) private var weather
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Suggestions") {
                let missing = PermissionCenter.Kind.allCases.filter { permissions.status($0) != .granted }
                if missing.isEmpty {
                    SettingsRow(title: "Everything Brim can use is allowed", detail: "Nice — every feature is ready.") {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    }
                } else {
                    ForEach(Array(missing.enumerated()), id: \.element) { index, kind in
                        if index > 0 { RowDivider() }
                        PermissionRow(kind: kind) {
                            if kind == .location {
                                weather.useCurrentLocation()
                            } else {
                                permissions.request(kind)
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { permissions.refresh() }
                        }
                    }
                }
            }
            SettingsSection(title: "Startup") {
                SettingsRow(title: "Open at Login", detail: launchError) {
                    Toggle("", isOn: $launchAtLogin).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                }
                RowDivider()
                SettingsRow(title: "Hello Intro", detail: "Say hello in a few languages when Brim starts.") {
                    HStack(spacing: 10) {
                        Button { activities.playGreeting() } label: { Image(systemName: "play.fill") }
                            .help("Play it now")
                        Toggle("", isOn: $settings.helloIntro).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
                RowDivider()
                ToggleRow(title: "Show the coffee cup in the menu bar", detail: "Click it to keep your Mac awake; right-click for Brim's menu.", isOn: $settings.showMenuBarIcon)
                if settings.showMenuBarIcon {
                    RowDivider()
                    ToggleRow(title: "Click keeps the Mac awake", detail: "Off, a click opens the menu instead.", isOn: $settings.menuBarClickKeepsAwake)
                    RowDivider()
                    ToggleRow(title: "Keep the display on too", detail: "Otherwise the screen may sleep while the Mac stays awake.", isOn: $settings.caffeineKeepsDisplayOn)
                    RowDivider()
                    SettingsRow(title: "Stay awake for") {
                        Picker("", selection: $settings.caffeineDefaultMinutes) {
                            ForEach(CaffeineService.Duration.allCases) { Text($0.title).tag($0.rawValue) }
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }
                }
            }
            SettingsSection(title: "Time Format", footer: "Used for events and clocks across Brim.") {
                Picker("", selection: $settings.timeFormat) {
                    ForEach(TimeFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(12)
            }
            SettingsSection(title: "Display") {
                SettingsRow(title: "Show the notch on") {
                    Picker("", selection: $settings.display) {
                        ForEach(DisplayChoice.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                RowDivider()
                ToggleRow(
                    title: "Show Brim when sharing your screen",
                    detail: settings.showInScreenSharing
                        ? "People watching your screen share, recordings and screenshots see the notch."
                        : "Off: screen sharing (Zoom, Meet, Discord, FaceTime…), recordings and screenshots leave the notch out. Only you see it.",
                    isOn: $settings.showInScreenSharing
                )
                RowDivider()
                ToggleRow(title: "Haptic feedback", detail: "A light tap from the trackpad when the notch opens or you switch tabs.", isOn: $settings.hapticFeedback)
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchError = nil
        } catch {
            launchError = "Couldn't change this: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct PermissionRow: View {
    let kind: PermissionCenter.Kind
    let action: () -> Void
    @Environment(PermissionCenter.self) private var permissions

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if permissions.waitingFor == kind {
                ProgressView().controlSize(.small)
            }
            switch permissions.status(kind) {
            case .needsRelaunch:
                Button("Relaunch Brim", action: action).keyboardShortcut(.defaultAction)
            case .denied:
                Button("Open Settings", action: action)
            default:
                if kind.tccService != nil, permissions.waitingFor == kind {
                    Button("Open Settings") { permissions.openSettings(kind) }
                } else {
                    Button("Allow", action: action)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var headline: String {
        permissions.status(kind) == .needsRelaunch ? "\(kind.title) Is Allowed" : "\(kind.title) Needs Access"
    }

    private var detail: String {
        if permissions.status(kind) == .needsRelaunch {
            return "macOS hands it over when Brim starts again."
        }
        if permissions.waitingFor == kind {
            return "Switch on Brim in System Settings › Privacy & Security › \(kind.title)."
        }
        return kind.reason
    }
}

// MARK: - Appearance

struct AppearancePane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var notch

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Motion", footer: "Every movement in the notch is a spring. Reduce Motion in System Settings replaces them with gentle fades.") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(MotionProfile.allCases) { profile in
                        MotionChoice(profile: profile, isSelected: settings.motionProfile == profile) {
                            settings.motionProfile = profile
                        }
                    }
                }
                .padding(12)
                RowDivider()
                SettingsRow(title: "Animation speed", detail: String(format: "%.2g×", settings.animationSpeed)) {
                    Slider(value: $settings.animationSpeed, in: 0.5...1.5, step: 0.05).frame(width: 200)
                }
                RowDivider()
                SettingsRow(title: "Try it") {
                    Button("Preview Animation") { preview() }
                }
            }
            SettingsSection(title: "Material", footer: "Liquid Glass picks up the colours of whatever is behind the notch. The tint keeps white text readable over bright windows.") {
                HStack(spacing: 10) {
                    ForEach(NotchMaterial.allCases) { material in
                        MaterialChoice(material: material, isSelected: settings.notchMaterial == material) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { settings.notchMaterial = material }
                        }
                    }
                }
                .padding(12)
                if settings.notchMaterial.isGlass {
                    RowDivider()
                    SettingsRow(title: "Glass tint", detail: settings.glassTint < 0.2 ? "Clear" : (settings.glassTint < 0.5 ? "Smoky" : "Dark")) {
                        Slider(value: $settings.glassTint, in: 0...0.85, step: 0.01).frame(width: 200)
                    }
                    RowDivider()
                    ToggleRow(title: "Keep the closed notch black", detail: "So it still blends into the camera housing; glass appears as it opens.", isOn: $settings.glassKeepsClosedBlack)
                    RowDivider()
                    ToggleRow(title: "Rim of light", detail: "A thin highlight along the glass edge.", isOn: $settings.glassRim)
                    if #unavailable(macOS 26) {
                        RowDivider()
                        SettingsRow(title: "Liquid Glass needs macOS 26", detail: "On this Mac the notch uses a frosted blur instead.") { EmptyView() }
                    }
                }
            }
            SettingsSection(title: "Notch") {
                SettingsRow(title: "Open size") {
                    Picker("", selection: $settings.panelSize) {
                        ForEach(PanelSize.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }
                RowDivider()
                ToggleRow(title: "Shadow under the open notch", isOn: $settings.showShadow)
            }
            SettingsSection(title: "Music") {
                ToggleRow(title: "Artwork glow", detail: "A soft halo of the album's colours behind the artwork.", isOn: $settings.artworkGlow)
                RowDivider()
                ToggleRow(title: "Tint with artwork colour", detail: "The equaliser takes the album's main colour.", isOn: $settings.tintWithArtwork)
                RowDivider()
                ToggleRow(title: "Equaliser beside the notch", isOn: $settings.showVisualizer)
            }
            SettingsSection(title: "Displays without a notch", footer: "On external displays and Macs without a camera housing, Brim shows a pill that appears when you hover the top centre of the screen.") {
                SettingsRow(title: "Pill width", detail: "\(Int(settings.pillWidth)) pt") {
                    Slider(value: $settings.pillWidth, in: 150...260, step: 2).frame(width: 200)
                }
                RowDivider()
                SettingsRow(title: "Pill height", detail: "\(Int(settings.pillHeight)) pt") {
                    Slider(value: $settings.pillHeight, in: 24...38, step: 1).frame(width: 200)
                }
            }
        }
    }

    private func preview() {
        notch.open(.home)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { notch.close() }
    }
}

private struct MaterialChoice: View {
    let material: NotchMaterial
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .top) {
                    LinearGradient(colors: [Color(red: 0.95, green: 0.55, blue: 0.35), Color(red: 0.45, green: 0.35, blue: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    preview
                        .frame(width: 92, height: 30)
                }
                .frame(height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: isSelected ? 2.5 : 1))
                Text(material.title).font(.callout.weight(isSelected ? .semibold : .regular))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(material.subtitle)
    }

    @ViewBuilder
    private var preview: some View {
        let shape = NotchShape(topRadius: 6, bottomRadius: 12)
        switch material {
        case .black:
            shape.fill(Color.black)
        case .liquidGlass:
            shape.fill(Color.black.opacity(0.35)).background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.4), lineWidth: 0.8))
        case .clearGlass:
            shape.fill(Color.white.opacity(0.08))
                .overlay(shape.stroke(Color.white.opacity(0.55), lineWidth: 0.8))
        }
    }
}

private struct MotionChoice: View {
    let profile: MotionProfile
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.title).fontWeight(.medium)
                    Text(profile.subtitle).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Behavior

struct BehaviorPane: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Opening") {
                ToggleRow(title: "Peek on Hover", detail: "While music plays, hovering opens a mini player instead of the full notch. Click it to open everything.", isOn: $settings.peekOnHover)
                RowDivider()
                ToggleRow(title: "Expand on Hover", detail: "Otherwise hovering only swells the notch, and a click opens it.", isOn: $settings.hoverToOpen)
                RowDivider()
                SettingsRow(title: "Hover delay", detail: "\(Int(settings.hoverDelay * 1000)) ms") {
                    Slider(value: $settings.hoverDelay, in: 0...0.8, step: 0.02).frame(width: 200)
                }
                RowDivider()
                ToggleRow(title: "Open the Shelf when dragging files", detail: "Drag a file toward the notch and it opens, ready to drop.", isOn: $settings.openShelfOnFileDrag)
            }
            SettingsSection(title: "Closing", footer: "Pin the notch from its header to keep it open regardless.") {
                ToggleRow(title: "Auto Collapse", detail: "Close when the pointer leaves.", isOn: $settings.autoCollapse)
                if settings.autoCollapse {
                    RowDivider()
                    SettingsRow(title: "Close delay", detail: "\(Int(settings.collapseDelay * 1000)) ms") {
                        Slider(value: $settings.collapseDelay, in: 0.05...2, step: 0.05).frame(width: 200)
                    }
                }
                RowDivider()
                ToggleRow(title: "Close when clicking elsewhere", isOn: $settings.closeOnClickOutside)
            }
            SettingsSection(title: "Tabs") {
                ToggleRow(title: "Reopen the last tab", isOn: $settings.rememberLastTab)
                if !settings.rememberLastTab {
                    RowDivider()
                    SettingsRow(title: "Open to") {
                        Picker("", selection: $settings.defaultTab) {
                            ForEach(settings.visibleTabs) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                    }
                }
            }
        }
    }
}

// MARK: - Tabs

struct TabsPane: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        SettingsSection(title: "Tabs in the notch", footer: "Switched-on tabs sit in the tab bar; the rest are one click away in the grid at the end of it. Change the order with the arrows. At least one stays on.") {
            ForEach(Array(settings.tabOrder.enumerated()), id: \.element) { index, tab in
                if index > 0 { RowDivider() }
                ReorderRow(
                    symbol: tab.symbol,
                    title: tab.title,
                    detail: tab.summary,
                    isOn: Binding(get: { !settings.hiddenTabs.contains(tab) }, set: { settings.setTab(tab, visible: $0) }),
                    canMoveUp: index > 0,
                    canMoveDown: index < settings.tabOrder.count - 1,
                    move: { delta in move(index, by: delta) }
                )
            }
        }
    }

    private func move(_ index: Int, by delta: Int) {
        var order = settings.tabOrder
        let target = index + delta
        guard order.indices.contains(target) else { return }
        order.swapAt(index, target)
        withAnimation { settings.tabOrder = order }
    }
}

struct ReorderRow: View {
    let symbol: String
    let title: String
    let detail: String
    @Binding var isOn: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 20)
                .foregroundStyle(isOn ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 2) {
                Button { move(-1) } label: { Image(systemName: "chevron.up") }.disabled(!canMoveUp)
                Button { move(1) } label: { Image(systemName: "chevron.down") }.disabled(!canMoveDown)
            }
            .buttonStyle(.borderless)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Live activities

struct ActivitiesPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "On the closed notch", footer: "Live activities widen the notch so you can see what's happening without opening it.") {
                ToggleRow(title: "Now Playing", detail: "Album art and an equaliser while music plays.", isOn: $settings.musicActivity)
                RowDivider()
                ToggleRow(title: "Song change banner", detail: "Shows the new title for a moment when the track changes.", isOn: $settings.trackChangePeek)
                RowDivider()
                ToggleRow(title: "Running timer", detail: "The time left beside the notch.", isOn: $settings.timerActivity)
            }
            SettingsSection(title: "Notices") {
                ToggleRow(title: "Volume", detail: "A level bar when you change the volume.", isOn: $settings.volumeHUD)
                RowDivider()
                ToggleRow(title: "Charging", detail: "When you plug in or unplug power.", isOn: $settings.chargingActivity)
                RowDivider()
                ToggleRow(title: "Battery alerts", detail: "At 20%, 10% and 5%, and when fully charged.", isOn: $settings.batteryAlerts)
                RowDivider()
                ToggleRow(title: "Unlock", detail: "A quick open-lock when you unlock your Mac.", isOn: $settings.unlockActivity)
                RowDivider()
                ToggleRow(title: "Notifications", detail: "Show every app's new notifications on the notch — WhatsApp, Discord, Messages and the rest. Click one to open the conversation. Needs Accessibility.", isOn: $settings.notificationActivity)
            }
            SettingsSection(title: "Privacy", footer: "Camera Guard listens only for the camera and microphone turning on — it never sees or hears anything.") {
                ToggleRow(
                    title: "Camera Guard",
                    detail: "Tell me the moment any app turns on the camera or microphone.",
                    isOn: Binding(get: { env.privacy.isArmed }, set: { armed in
                        env.privacy.setArmed(armed)
                        settings.cameraGuard = armed
                    })
                )
            }
        }
    }
}

// MARK: - Timer

struct TimerPane: View {
    @Environment(AppSettings.self) private var settings
    @State private var presetsText = ""

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Timer") {
                ToggleRow(title: "Play a sound when time is up", isOn: $settings.timerSound)
                RowDivider()
                SettingsRow(title: "Presets", detail: "Minutes, separated by commas.") {
                    TextField("1, 5, 10, 15, 25, 45", text: $presetsText)
                        .frame(width: 200)
                        .onSubmit(savePresets)
                        .onAppear { presetsText = settings.timerPresets.map(String.init).joined(separator: ", ") }
                }
            }
            SettingsSection(title: "Pomodoro focus") {
                StepperRow(title: "Focus", value: $settings.pomodoroFocusMinutes, range: 5...120, unit: "min")
                RowDivider()
                StepperRow(title: "Short break", value: $settings.pomodoroShortBreakMinutes, range: 1...30, unit: "min")
                RowDivider()
                StepperRow(title: "Long break", value: $settings.pomodoroLongBreakMinutes, range: 5...60, unit: "min")
                RowDivider()
                StepperRow(title: "Sessions before a long break", value: $settings.pomodoroSessions, range: 2...8, unit: "")
                RowDivider()
                ToggleRow(title: "Start the next phase automatically", isOn: $settings.pomodoroAutoStart)
            }
        }
    }

    private func savePresets() {
        let values = presetsText
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .compactMap { Int($0) }
            .filter { (1...600).contains($0) }
        let unique = Array(NSOrderedSet(array: values)) as? [Int] ?? values
        if !unique.isEmpty { settings.timerPresets = Array(unique.prefix(6)) }
        presetsText = settings.timerPresets.map(String.init).joined(separator: ", ")
    }
}

private struct StepperRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String

    var body: some View {
        SettingsRow(title: title) {
            Stepper(value: $value, in: range) {
                Text(unit.isEmpty ? "\(value)" : "\(value) \(unit)").monospacedDigit()
            }
        }
    }
}

// MARK: - Shelf

struct ShelfPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ShelfStore.self) private var shelf

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "Shelf", footer: "The shelf remembers its files across restarts. Files stay where they are; Brim only keeps a reference. Text and images dropped from other apps are saved in Brim's Application Support folder.") {
                ToggleRow(title: "Remove items after dragging them out", isOn: $settings.shelfRemoveAfterDragOut)
                RowDivider()
                SettingsRow(title: "\(shelf.items.count) item\(shelf.items.count == 1 ? "" : "s") on the shelf") {
                    Button("Clear Shelf") { shelf.clear() }.disabled(shelf.isEmpty)
                }
            }
        }
    }
}

// MARK: - Clipboard

struct ClipboardPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ClipboardService.self) private var clipboard

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(title: "History", footer: "History never leaves this Mac. Pinned items are kept no matter the limit.") {
                ToggleRow(title: "Keep clipboard history", isOn: $settings.clipboardEnabled)
                RowDivider()
                SettingsRow(title: "Remember up to") {
                    Picker("", selection: $settings.clipboardLimit) {
                        ForEach([25, 50, 100, 200, 500], id: \.self) { Text("\($0) items").tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 130)
                }
                RowDivider()
                ToggleRow(title: "Save copied images", isOn: $settings.clipboardCaptureImages)
                RowDivider()
                SettingsRow(title: "\(clipboard.history.entries.count) items saved") {
                    Button("Clear History…") { clipboard.clearUnpinned() }
                }
            }
            SettingsSection(title: "Privacy", footer: "Password managers mark what they copy as concealed; Brim skips it. Copies made in the apps below are never saved.") {
                ToggleRow(title: "Ignore concealed and temporary copies", isOn: $settings.clipboardIgnoreConcealed)
                RowDivider()
                ForEach(settings.clipboardExcludedApps, id: \.self) { bundle in
                    HStack(spacing: 10) {
                        if let icon = NSWorkspace.shared.appIcon(for: bundle) {
                            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                        } else {
                            Image(systemName: "app.dashed").frame(width: 20)
                        }
                        Text(NSWorkspace.shared.appName(for: bundle) ?? bundle)
                        Spacer()
                        Button { settings.clipboardExcludedApps.removeAll { $0 == bundle } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                }
                RowDivider()
                SettingsRow(title: "Excluded apps") {
                    Button("Add App…", action: addExcludedApp)
                }
            }
        }
    }

    private func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let bundles = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        for bundle in bundles where !settings.clipboardExcludedApps.contains(bundle) {
            settings.clipboardExcludedApps.append(bundle)
        }
    }
}

// MARK: - Quick Settings

struct QuickSettingsPane: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        SettingsSection(title: "Switches", footer: "Choose the switches in the Quick Settings tab and their order.") {
            ForEach(Array(settings.quickToggleOrder.enumerated()), id: \.element) { index, toggle in
                if index > 0 { RowDivider() }
                ReorderRow(
                    symbol: symbol(toggle),
                    title: toggle.title,
                    detail: toggle.summary,
                    isOn: Binding(get: { !settings.hiddenQuickToggles.contains(toggle) }, set: { settings.setQuickToggle(toggle, visible: $0) }),
                    canMoveUp: index > 0,
                    canMoveDown: index < settings.quickToggleOrder.count - 1,
                    move: { delta in
                        var order = settings.quickToggleOrder
                        let target = index + delta
                        guard order.indices.contains(target) else { return }
                        order.swapAt(index, target)
                        withAnimation { settings.quickToggleOrder = order }
                    }
                )
            }
        }
    }

    private func symbol(_ toggle: QuickToggle) -> String {
        switch toggle {
        case .caffeine: "cup.and.saucer.fill"
        case .muteSound: "speaker.wave.2.fill"
        case .muteMic: "mic.fill"
        case .darkMode: "moon.fill"
        case .screenshot: "camera.viewfinder"
        case .colorPicker: "eyedropper"
        case .clipboardCapture: "doc.on.clipboard.fill"
        case .lockScreen: "lock.fill"
        case .displaySleep: "display"
        }
    }
}

// MARK: - Lock screen

struct LockScreenPane: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection(
                title: "Lock screen",
                footer: "Brim draws its widgets in a window-server layer above the lock screen, the same approach other notch apps use. Clicks outside the widgets reach the password field as usual."
            ) {
                ToggleRow(title: "Show Brim on the lock screen", detail: "Now Playing and battery cards under the clock, and a lock in the notch.", isOn: $settings.lockScreenWidgets)
                if settings.lockScreenWidgets {
                    RowDivider()
                    ToggleRow(title: "Now Playing card", detail: "Artwork, progress and playback controls while music plays.", isOn: $settings.lockScreenMusic)
                    RowDivider()
                    ToggleRow(title: "Battery card", detail: "Your charge, under Now Playing.", isOn: $settings.lockBatteryCard)
                    RowDivider()
                    ToggleRow(title: "Battery in the notch", isOn: $settings.lockScreenBattery)
                }
                RowDivider()
                ToggleRow(title: "Lock and unlock sounds", isOn: $settings.lockSounds)
            }
            if settings.lockScreenWidgets {
                SettingsSection(title: "Wallpaper while music plays", footer: "The album art becomes the lock-screen wallpaper, under the system clock and password field, and your own wallpaper comes back the moment you unlock. If Brim ever quits while locked, it puts your wallpaper back when it next opens.") {
                    SettingsRow(title: "Wallpaper") {
                        Picker("", selection: $settings.lockWallpaper) {
                            ForEach(LockWallpaperStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 260)
                    }
                    if settings.lockWallpaper != .off {
                        RowDivider()
                        SettingsRow(title: "Dim the artwork", detail: "\(Int(settings.lockWallpaperDim * 100))%") {
                            Slider(value: $settings.lockWallpaperDim, in: 0...0.6, step: 0.02).frame(width: 200)
                        }
                    }
                }
                SettingsSection(title: "Cards") {
                    ToggleRow(title: "Liquid Glass", detail: "Frosted glass over the artwork. Off, the cards are dark.", isOn: $settings.lockGlassCard)
                    RowDivider()
                    ToggleRow(title: "Lyrics under the controls", detail: "The line being sung, when synced lyrics are available.", isOn: $settings.lockShowLyrics)
                    RowDivider()
                    SettingsRow(title: "Size", detail: "\(Int(settings.lockCardScale * 100))%") {
                        Slider(value: $settings.lockCardScale, in: 0.8...1.3, step: 0.05).frame(width: 200)
                    }
                    RowDivider()
                    SettingsRow(title: "Position", detail: settings.lockWidgetOffset == 0 ? "Under the clock" : "\(Int(abs(settings.lockWidgetOffset))) pt \(settings.lockWidgetOffset > 0 ? "higher" : "lower")") {
                        Slider(value: $settings.lockWidgetOffset, in: -200...120, step: 10).frame(width: 200)
                    }
                }
            }
            SettingsSection {
                SettingsRow(title: "Preview", detail: "Shows the lock-screen widgets on your desktop for a few seconds — play some music first to see the artwork.") {
                    Button("Preview") { env.previewLockScreen() }
                }
                RowDivider()
                SettingsRow(title: "Try it", detail: "Locks your Mac now. Unlock as usual with Touch ID or your password.") {
                    Button("Lock Screen") { env.lockScreen() }
                }
            }
        }
    }
}

// MARK: - About

struct AboutPane: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NowPlayingService.self) private var nowPlaying
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .padding(.top, 20)
            VStack(spacing: 4) {
                Text("Brim").font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Version \(AppInfo.version) (\(AppInfo.build))").foregroundStyle(.secondary)
                Text("Your notch, filled to the brim. Open source under the MIT License.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let url = AppInfo.repositoryURL {
                Link("View on GitHub", destination: url)
            }
            UpdatesSection()
            SettingsSection(title: "Diagnostics") {
                SettingsRow(title: "Now Playing source") {
                    Text(nowPlaying.providerName.isEmpty ? "Starting…" : nowPlaying.providerName).foregroundStyle(.secondary)
                }
                RowDivider()
                SettingsRow(title: "Settings and data", detail: "Clipboard history and the shelf index live in Application Support/Brim.") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppInfo.supportDirectory]) }
                }
                RowDivider()
                SettingsRow(title: "Reset all settings", detail: "Brim quits; open it again to start fresh.") {
                    Button("Reset…", role: .destructive) { confirmReset = true }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .confirmationDialog("Reset all Brim settings?", isPresented: $confirmReset) {
            Button("Reset and Quit", role: .destructive) {
                settings.resetAll()
                NSApp.terminate(nil)
            }
        } message: {
            Text("Your clipboard history and shelf are kept.")
        }
    }
}

private struct UpdatesSection: View {
    @Environment(AppSettings.self) private var settings
    @Environment(UpdateService.self) private var updates

    var body: some View {
        @Bindable var settings = settings
        SettingsSection(title: "Updates", footer: "Updates come from Brim's GitHub releases. Each one is checked against its checksum and signature before it's installed, and keeps every permission you've given Brim.") {
            SettingsRow(title: title, detail: updates.statusText) {
                action
            }
            if case .downloading(_, let progress) = updates.phase {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
            RowDivider()
            ToggleRow(title: "Check for updates automatically", detail: "Every few hours, and after your Mac wakes.", isOn: $settings.checkForUpdates)
            RowDivider()
            ToggleRow(
                title: "Install updates automatically",
                detail: "Downloads in the background and installs when you step away for a minute, or when Brim quits. Brim reopens by itself.",
                isOn: $settings.autoInstallUpdates
            )
        }
    }

    private var title: String {
        switch updates.phase {
        case .available(let release, _), .downloading(let release, _), .ready(let release), .installing(let release):
            "Brim \(release.version)"
        case .failed:
            "Couldn't check for updates"
        default:
            "Brim \(AppInfo.version)"
        }
    }

    @ViewBuilder
    private var action: some View {
        switch updates.phase {
        case .checking:
            ProgressView().controlSize(.small)
        case .available(let release, _):
            HStack(spacing: 8) {
                Link("Release Notes", destination: release.page)
                if release.archive != nil {
                    Button("Download and Install") { updates.download(release) }
                } else {
                    Button("Download") { NSWorkspace.shared.open(release.page) }
                }
            }
        case .downloading:
            ProgressView().controlSize(.small)
        case .ready(let release):
            HStack(spacing: 8) {
                Link("Release Notes", destination: release.page)
                Button("Restart to Update") { updates.install() }.keyboardShortcut(.defaultAction)
            }
        case .installing:
            ProgressView().controlSize(.small)
        default:
            Button("Check Now") { updates.check(userInitiated: true) }
        }
    }
}
