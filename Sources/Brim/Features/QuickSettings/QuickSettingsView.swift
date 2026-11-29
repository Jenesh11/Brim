import SwiftUI

/// Brim's most-used preferences, and one-tap switches for your Mac. Which Mac switches
/// appear, and in what order, is set in Settings › Quick Settings.
struct QuickSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var model

    var body: some View {
        @Bindable var settings = settings
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("Notch")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    SettingTile(symbol: "music.note.tv.fill", title: "Peek on Hover", tint: Color(red: 1, green: 0.42, blue: 0.5), isOn: $settings.peekOnHover)
                    SettingTile(symbol: "cursorarrow.motionlines", title: "Expand on Hover", tint: Color(red: 0.35, green: 0.8, blue: 0.95), isOn: $settings.hoverToOpen)
                    SettingTile(symbol: "arrow.down.right.and.arrow.up.left", title: "Auto Collapse", tint: Theme.accent, isOn: $settings.autoCollapse)
                    SettingTile(
                        symbol: "pin.fill",
                        title: "Pin Notch",
                        tint: Theme.orange,
                        isOn: Binding(get: { model.isPinned }, set: { _ in model.togglePin() })
                    )
                    SettingTile(symbol: "music.note", title: "Now Playing", tint: Theme.red, isOn: $settings.musicActivity)
                    SettingTile(symbol: "quote.bubble.fill", title: "Synced Lyrics", tint: Color(red: 0.75, green: 0.55, blue: 1), isOn: $settings.syncedLyrics)
                    SettingTile(symbol: "hand.tap.fill", title: "Haptics", tint: Theme.green, isOn: $settings.hapticFeedback)
                    SettingTile(symbol: "slider.horizontal.3", title: "Volume HUD", tint: Theme.yellow, isOn: $settings.volumeHUD)
                }
                SectionTitle("Your Mac")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(settings.visibleQuickToggles) { toggle in
                        QuickToggleTile(toggle: toggle)
                    }
                }
                Button {
                    model.close()
                    env.showSettings()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text("All Settings").font(.notch(12.5, weight: .semibold)).foregroundStyle(.white)
                            Text("Appearance, behavior, tabs, lock screen and more").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.tertiary)
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(PressableStyle(pressedScale: 0.97))
            }
            .padding(.bottom, 4)
        }
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.notch(10, weight: .bold))
            .foregroundStyle(Theme.tertiary)
            .padding(.leading, 2)
    }
}

/// A Brim preference as a pill: coloured icon when on.
private struct SettingTile: View {
    let symbol: String
    let title: String
    let tint: Color
    @Binding var isOn: Bool

    @Environment(AppSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(Motion.animation(.micro, settings)) { isOn.toggle() }
            Haptics.tap(settings)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isOn ? .white : Theme.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(isOn ? tint : Color.white.opacity(0.1)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.notch(11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.85)
                    Text(isOn ? "On" : "Off").font(.notch(10)).foregroundStyle(Theme.tertiary)
                        .contentTransition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
            .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.95))
        .trackingHover($hovering)
    }
}

/// A switch for the Mac itself.
private struct QuickToggleTile: View {
    let toggle: QuickToggle

    @Environment(AppEnvironment.self) private var env
    @Environment(AppSettings.self) private var settings
    @Environment(AudioService.self) private var audio
    @Environment(CaffeineService.self) private var caffeine
    @Environment(SystemActions.self) private var system
    @Environment(NotchModel.self) private var model
    @State private var hovering = false
    @State private var bounce = 0

    var body: some View {
        Button(action: perform) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isOn ? .black : .white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(isOn ? tint : Color.white.opacity(0.12)))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: bounce)
                VStack(alignment: .leading, spacing: 0) {
                    Text(toggle.title).font(.notch(11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.85)
                    Text(status).font(.notch(10)).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
            .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.94))
        .trackingHover($hovering)
        .animation(Motion.animation(.micro, settings), value: isOn)
        .help(toggle.summary)
    }

    private func perform() {
        bounce += 1
        Haptics.tap(settings)
        switch toggle {
        case .caffeine: caffeine.toggle()
        case .muteSound: audio.toggleOutputMute()
        case .muteMic: audio.toggleInputMute()
        case .darkMode: system.toggleDarkMode()
        case .screenshot: env.runTool { env.capture.captureScreenshot() }
        case .colorPicker: env.pickColor()
        case .clipboardCapture: settings.clipboardEnabled.toggle()
        case .lockScreen: env.lockScreen()
        case .displaySleep:
            model.close()
            system.sleepDisplay()
        }
    }

    private var isOn: Bool {
        switch toggle {
        case .caffeine: caffeine.isActive
        case .muteSound: audio.isOutputMuted
        case .muteMic: audio.isInputMuted
        case .darkMode: system.isDarkMode
        case .clipboardCapture: settings.clipboardEnabled
        case .screenshot, .colorPicker, .lockScreen, .displaySleep: false
        }
    }

    private var tint: Color {
        switch toggle {
        case .caffeine: Theme.orange
        case .muteSound, .muteMic: Theme.red
        case .darkMode: Color(red: 0.62, green: 0.56, blue: 1)
        case .clipboardCapture: Theme.green
        default: .white
        }
    }

    private var symbol: String {
        switch toggle {
        case .caffeine: caffeine.isActive ? "cup.and.saucer.fill" : "cup.and.saucer"
        case .muteSound: audio.isOutputMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
        case .muteMic: audio.isInputMuted ? "mic.slash.fill" : "mic.fill"
        case .darkMode: system.isDarkMode ? "moon.fill" : "sun.max.fill"
        case .screenshot: "camera.viewfinder"
        case .colorPicker: "eyedropper"
        case .clipboardCapture: settings.clipboardEnabled ? "doc.on.clipboard.fill" : "doc.on.clipboard"
        case .lockScreen: "lock.fill"
        case .displaySleep: "display"
        }
    }

    private var status: String {
        switch toggle {
        case .caffeine: caffeine.isActive ? "Awake" : "Off"
        case .muteSound: audio.isOutputMuted ? "Muted" : "\(Int(audio.volume * 100))%"
        case .muteMic: audio.isInputMuted ? "Muted" : "Live"
        case .darkMode: system.isDarkMode ? "Dark" : "Light"
        case .screenshot: "Capture"
        case .colorPicker: "Copy a hex"
        case .clipboardCapture: settings.clipboardEnabled ? "Recording" : "Paused"
        case .lockScreen: "Lock now"
        case .displaySleep: "Sleep display"
        }
    }
}
