import AppKit
import SwiftUI

/// Focus modes as big switches, a one-click focus session, and help setting up the
/// shortcut each mode needs.
struct FocusView: View {
    @Environment(FocusService.self) private var focus
    @Environment(TimerService.self) private var timer
    @Environment(AppSettings.self) private var settings
    @State private var settingUp: FocusService.Mode?

    var body: some View {
        ZStack {
            if let mode = settingUp {
                SetupCard(mode: mode) {
                    withAnimation(Motion.animation(.content, settings)) { settingUp = nil }
                    focus.refresh()
                }
                .transition(.tabSlide(direction: 1))
            } else {
                main.transition(.tabSlide(direction: -1))
            }
        }
        .onAppear { focus.start() }
        .onDisappear { focus.stop() }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(focus.modes) { mode in
                        ModeTile(mode: mode, isActive: focus.activeID == mode.id, isSetUp: focus.isSetUp(mode), isBusy: focus.busyID == mode.id) {
                            if focus.isSetUp(mode) {
                                focus.toggle(mode)
                                Haptics.tap(settings, .levelChange)
                            } else {
                                withAnimation(Motion.animation(.content, settings)) { settingUp = mode }
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Text("Click to switch Focus. Click the active one to end it.")
                    .font(.notch(10.5))
                    .foregroundStyle(Theme.tertiary)
                Spacer()
                PillButton(title: timer.isActive && timer.mode == .pomodoro ? "Focusing…" : "Focus 25 min", symbol: "brain.head.profile", tint: Theme.red.opacity(0.85)) {
                    startSession()
                }
                Button("Focus Settings") { focus.openFocusSettings() }
                    .buttonStyle(PressableStyle(pressedScale: 0.94))
                    .font(.notch(10.5, weight: .bold))
                    .foregroundStyle(Color(nsColor: .systemPurple))
            }
        }
    }

    /// Starts a Pomodoro and turns Do Not Disturb on with it, when that's set up.
    private func startSession() {
        if !(timer.isActive && timer.mode == .pomodoro) { timer.startPomodoro() }
        if let dnd = focus.modes.first, focus.isSetUp(dnd), focus.activeID != dnd.id {
            focus.toggle(dnd)
        }
        Haptics.tap(settings, .levelChange)
    }
}

private struct ModeTile: View {
    let mode: FocusService.Mode
    let isActive: Bool
    let isSetUp: Bool
    let isBusy: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isActive ? .white : mode.color)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(isActive ? mode.color : mode.color.opacity(0.18)))
                    .symbolEffect(.bounce, value: isActive)
                VStack(alignment: .leading, spacing: 0) {
                    Text(mode.name)
                        .font(.notch(12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(isActive ? "On" : (isSetUp ? "Off" : "Needs a shortcut"))
                        .font(.notch(10.5))
                        .foregroundStyle(isActive ? mode.color : Theme.tertiary)
                }
                Spacer(minLength: 4)
                if isBusy {
                    ProgressView().controlSize(.small)
                } else if !isSetUp {
                    Text("Set Up")
                        .font(.notch(10.5, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(Theme.control))
                }
            }
            .padding(9)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isActive ? mode.color.opacity(0.2) : (hovering ? Theme.cardHover : Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(isActive ? mode.color.opacity(0.5) : Theme.cardStroke))
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.96))
        .trackingHover($hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isActive)
    }
}

/// Walks through making the shortcut a Focus mode needs.
private struct SetupCard: View {
    let mode: FocusService.Mode
    let done: () -> Void
    @Environment(FocusService.self) private var focus
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: mode.symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(mode.color))
            VStack(alignment: .leading, spacing: 6) {
                Text("Set up \(mode.name)")
                    .font(.notch(15, weight: .bold))
                    .foregroundStyle(.white)
                step(1, "In Shortcuts, make a new shortcut.")
                step(2, "Add the **Set Focus** action, choose **\(mode.name)**, and set it to **Toggle**.")
                HStack(spacing: 6) {
                    step(3, "Name it")
                    Text(mode.shortcutName)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.control))
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(mode.shortcutName, forType: .string)
                        copied = true
                    }
                    .buttonStyle(PressableStyle(pressedScale: 0.92))
                    .font(.notch(10.5, weight: .bold))
                    .foregroundStyle(copied ? Theme.green : Theme.accent)
                }
                HStack(spacing: 8) {
                    PillButton(title: "Open Shortcuts", symbol: "square.stack.3d.up.fill", tint: mode.color) { focus.openShortcuts() }
                    PillButton(title: "Done", symbol: "checkmark", action: done)
                }
                .padding(.top, 4)
            }
            Spacer()
        }
        .padding(14)
        .notchCard(padding: 0)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(number)")
                .font(.notch(10, weight: .heavy))
                .foregroundStyle(.black)
                .frame(width: 15, height: 15)
                .background(Circle().fill(Color.white.opacity(0.8)))
            Text(text)
                .font(.notch(12))
                .foregroundStyle(Theme.secondary)
        }
    }
}
