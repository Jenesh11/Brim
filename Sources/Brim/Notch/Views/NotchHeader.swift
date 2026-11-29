import SwiftUI

/// Collects the frames of header controls so popovers can hang right below them.
struct HeaderAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func headerAnchor(_ id: String) -> some View {
        anchorPreference(key: HeaderAnchorKey.self, value: .bounds) { [id: $0] }
    }
}

/// Tabs on the left of the camera, controls on the right.
struct NotchHeader: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            TabBar()
            Spacer(minLength: model.metrics.notchSize.width + 16)
            HeaderControls()
        }
        .padding(.horizontal, 12)
    }
}

struct TabBar: View {
    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(ShelfStore.self) private var shelf
    @Namespace private var tabNamespace

    var body: some View {
        // The selected tab shows its name; a tab picked from the grid joins the bar
        // while it's open. If that doesn't fit, names drop away before anything clips.
        ViewThatFits(in: .horizontal) {
            row(showTitle: true, maxIcons: .max)
            row(showTitle: false, maxIcons: .max)
            row(showTitle: false, maxIcons: 5)
        }
        .frame(width: model.tabBarWidth, alignment: .leading)
    }

    private func row(showTitle: Bool, maxIcons: Int) -> some View {
        let visible = Array(settings.visibleTabs.prefix(maxIcons))
        let extra = visible.contains(model.selectedTab) ? nil : model.selectedTab
        return HStack(spacing: 1) {
            ForEach(visible) { tab in
                button(tab, showTitle: showTitle)
            }
            if let extra {
                button(extra, showTitle: true)
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
            }
            Button { model.toggleOverlay(.tabs) } label: {
                HeaderGlyph(symbol: "square.grid.2x2", isActive: model.overlay == .tabs)
            }
            .buttonStyle(PressableStyle())
            .headerAnchor("tabs")
            .help("All tabs")
        }
        .fixedSize()
    }

    private func button(_ tab: NotchTab, showTitle: Bool) -> some View {
        TabButton(
            tab: tab,
            isSelected: model.selectedTab == tab,
            showTitle: showTitle,
            badge: tab == .shelf ? shelf.items.count : 0,
            namespace: tabNamespace
        ) {
            model.select(tab)
            Haptics.tap(settings)
        }
    }
}

/// Every tab in a grid, grouped, under the header's grid button. Right-click a tab to
/// add it to or remove it from the tab bar.
struct TabsFlyout: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings
    var maxHeight: CGFloat

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(settings.tabOrder) { tab in
                        TabTile(tab: tab, isSelected: model.selectedTab == tab, inBar: !settings.hiddenTabs.contains(tab)) {
                            model.select(tab)
                            model.showOverlay(nil)
                            Haptics.tap(settings)
                        }
                        .contextMenu {
                            if settings.hiddenTabs.contains(tab) {
                                Button("Add to Tab Bar") { withAnimation(Motion.animation(.content, settings)) { settings.setTab(tab, visible: true) } }
                            } else {
                                Button("Remove from Tab Bar") { withAnimation(Motion.animation(.content, settings)) { settings.setTab(tab, visible: false) } }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: max(80, maxHeight - 36))
            HStack(spacing: 6) {
                Image(systemName: "contextualmenu.and.cursorarrow")
                    .font(.system(size: 9.5, weight: .semibold))
                Text("Right-click a tab to pin it to the bar")
                    .font(.notch(10))
                Spacer()
                Button {
                    model.close()
                    env.showSettings(.tabs)
                } label: {
                    Text("Edit Tabs…").font(.notch(10.5, weight: .semibold))
                }
                .buttonStyle(PressableStyle(pressedScale: 0.94))
            }
            .foregroundStyle(Theme.tertiary)
            .padding(.horizontal, 4)
        }
        .padding(10)
        .background(FlyoutBackground())
    }
}

private struct TabTile: View {
    let tab: NotchTab
    let isSelected: Bool
    let inBar: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? .black : tab.tint)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(isSelected ? tab.tint : tab.tint.opacity(hovering ? 0.24 : 0.14)))
                Text(tab.shortTitle)
                    .font(.notch(9.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(hovering ? Theme.cardHover : .clear))
            .overlay(alignment: .topTrailing) {
                if inBar {
                    Circle().fill(Color.white.opacity(0.45)).frame(width: 4, height: 4).padding(6)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.9))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .help(tab.summary)
    }
}

/// The dark, rounded backing shared by the notch's popovers.
struct FlyoutBackground: View {
    var radius: CGFloat = 18

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(white: 0.115))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
            .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
    }
}

private struct TabButton: View {
    let tab: NotchTab
    let isSelected: Bool
    var showTitle = true
    let badge: Int
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                if isSelected && showTitle {
                    Text(tab.title)
                        .font(.notch(12, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
                }
            }
            .foregroundStyle(isSelected ? .white : .white.opacity(hovering ? 0.85 : 0.5))
            .padding(.horizontal, isSelected && showTitle ? 11 : 0)
            .frame(minWidth: 28, minHeight: 26)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .matchedGeometryEffect(id: "selectedTab", in: namespace)
                } else if hovering {
                    Capsule().fill(Color.white.opacity(0.07))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if badge > 0, !isSelected {
                    Text("\(badge)")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .offset(x: -2, y: 1)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.88))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(tab.title)
    }
}

/// An icon in the header's style, used inside buttons and menu buttons.
struct HeaderGlyph: View {
    let symbol: String
    var size: CGFloat = 12.5
    var isActive = false
    var activeTint: Color = .white

    @State private var hovering = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(isActive ? activeTint : .white.opacity(hovering ? 0.95 : 0.6))
            .frame(width: 27, height: 26)
            .background(Circle().fill(isActive ? activeTint.opacity(0.18) : (hovering ? Theme.controlHover : .clear)))
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Battery, stats, microphone, sound, the ⋯ tools menu, pin and lock.
struct HeaderControls: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NotchModel.self) private var model
    @Environment(BatteryService.self) private var battery
    @Environment(AudioService.self) private var audio
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 2) {
            if battery.hasBattery {
                BatteryPill()
                    .headerAnchor("battery")
                    .padding(.trailing, 4)
            }
            Button { model.toggleOverlay(.stats) } label: {
                HeaderGlyph(symbol: "gauge.with.dots.needle.50percent", isActive: model.overlay == .stats)
            }
            .buttonStyle(PressableStyle())
            .headerAnchor("stats")
            .help("CPU, temperature, memory, disks and network")

            Button {
                withAnimation(Motion.animation(.micro, settings)) { audio.toggleInputMute() }
                Haptics.tap(settings)
            } label: {
                HeaderGlyph(symbol: audio.isInputMuted ? "mic.slash.fill" : "mic.fill", isActive: audio.isInputMuted, activeTint: Theme.red)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PressableStyle())
            .help(audio.isInputMuted ? "Unmute microphone" : "Mute microphone")

            SpeakerButton()
                .headerAnchor("volume")

            NotchMenuButton(makeMenu: { NotchMenus.actions(env) }) {
                HeaderGlyph(symbol: "ellipsis")
            }
            .help("Tools")

            Button { model.togglePin() } label: {
                HeaderGlyph(symbol: model.isPinned ? "pin.fill" : "pin", size: 12, isActive: model.isPinned, activeTint: Theme.accent)
                    .rotationEffect(.degrees(model.isPinned ? 35 : 0))
            }
            .buttonStyle(PressableStyle())
            .help(model.isPinned ? "Unpin — let the notch close again" : "Pin — keep the notch open")

            LockButton()
        }
    }
}

/// Click to lock; press and hold to turn the display off.
private struct LockButton: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NotchModel.self) private var model
    @State private var pressing = false

    var body: some View {
        HeaderGlyph(symbol: "lock.fill", size: 11.5)
            .scaleEffect(pressing ? 0.86 : 1)
            .onTapGesture { env.lockScreen() }
            .onLongPressGesture(minimumDuration: 0.6, maximumDistance: 10) {
                model.close()
                env.system.sleepDisplay()
            } onPressingChanged: { pressing = $0 }
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pressing)
            .help("Lock — press and hold to turn off the display")
    }
}

/// Opens its popover after resting on it, closes it after leaving both.
private struct HoverPopover: ViewModifier {
    let overlay: NotchModel.Overlay
    @Environment(NotchModel.self) private var model
    @State private var work: DispatchWorkItem?

    func body(content: Content) -> some View {
        content.onHover { hovering in
            model.isPopoverAnchorHovered = hovering
            work?.cancel()
            let next = DispatchWorkItem {
                if hovering {
                    if model.overlay == nil || model.overlay == .battery || model.overlay == .volume {
                        model.showOverlay(overlay)
                    }
                } else if model.overlay == overlay, !model.isPopoverHovered, !model.isPopoverAnchorHovered {
                    model.showOverlay(nil)
                }
            }
            work = next
            DispatchQueue.main.asyncAfter(deadline: .now() + (hovering ? 0.3 : 0.45), execute: next)
        }
    }
}

private struct BatteryPill: View {
    @Environment(BatteryService.self) private var battery
    @Environment(NotchModel.self) private var model
    @State private var hovering = false

    var body: some View {
        Button { model.toggleOverlay(.battery) } label: {
            HStack(spacing: 4) {
                Image(systemName: battery.symbol)
                    .font(.system(size: 14))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(battery.tintColor, .white.opacity(0.55))
                Text("\(battery.level)%")
                    .font(.notch(11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.9))
                    .contentTransition(.numericText(value: Double(battery.level)))
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Capsule().fill(model.overlay == .battery ? Color.white.opacity(0.22) : (hovering ? Theme.controlHover : Theme.control)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.92))
        .onHover { hovering = $0 }
        .modifier(HoverPopover(overlay: .battery))
    }
}

/// Click to mute or unmute; rest on it for the volume slider.
private struct SpeakerButton: View {
    @Environment(AudioService.self) private var audio
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Button {
            withAnimation(Motion.animation(.micro, settings)) { audio.toggleOutputMute() }
            Haptics.tap(settings)
        } label: {
            HeaderGlyph(
                symbol: audio.isOutputMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                isActive: audio.isOutputMuted,
                activeTint: Theme.red
            )
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle())
        .modifier(HoverPopover(overlay: .volume))
        .help(audio.isOutputMuted ? "Unmute — rest here for volume" : "Mute — rest here for volume")
    }
}

extension BatteryService {
    var tintColor: Color {
        if isCharging { return Theme.green }
        if isLowPowerMode { return Theme.yellow }
        return level <= 20 && !isPluggedIn ? Theme.red : .white
    }
}
