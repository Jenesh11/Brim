import SwiftUI

/// The open notch: header (tabs on the left, controls on the right, the camera in the
/// middle), the selected tab, and popovers anchored under their header controls.
struct OpenNotchView: View {
    @Environment(NotchModel.self) private var model
    @Environment(ShelfStore.self) private var shelf

    var body: some View {
        VStack(spacing: 0) {
            NotchHeader()
                .frame(height: model.headerHeight)
            TabContainer()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 16)
        }
        .overlay {
            // Tap anywhere else in the notch to dismiss a popover opened by a click. Hover
            // popovers (battery, volume) close on their own when the pointer leaves; a
            // layer here would cover their button, end the hover and make them flicker.
            if let overlay = model.overlay, !overlay.opensOnHover {
                Color.black.opacity(0.001)
                    .onTapGesture { model.showOverlay(nil) }
            }
        }
        .overlayPreferenceValue(HeaderAnchorKey.self) { anchors in
            GeometryReader { proxy in
                if let overlay = model.overlay, let anchor = anchors[overlay.anchor] {
                    let rect = proxy[anchor]
                    let width = Self.width(of: overlay)
                    let x = min(max(12, rect.midX - width / 2), proxy.size.width - width - 12)
                    let top = rect.maxY + 6
                    popover(overlay, maxHeight: proxy.size.height - top - 12)
                        .frame(width: width)
                        .offset(x: x, y: top)
                        .transition(.popover(from: UnitPoint(x: (rect.midX - x) / width, y: 0)))
                        .id(overlay)
                }
            }
        }
        .onDrop(of: ShelfStore.dropTypes, isTargeted: Binding(
            get: { model.isDropTargeted },
            set: { targeted in
                model.isDropTargeted = targeted
                if targeted { model.select(.shelf) }
            }
        )) { providers in
            model.select(.shelf)
            return shelf.handleDrop(providers)
        }
    }

    @ViewBuilder
    private func popover(_ overlay: NotchModel.Overlay, maxHeight: CGFloat) -> some View {
        switch overlay {
        case .stats: StatsFlyout(maxHeight: max(120, maxHeight - 24))
        case .battery: BatteryFlyout()
        case .volume, .output: VolumeFlyout()
        case .tabs: TabsFlyout(maxHeight: maxHeight)
        case .menu: EmptyView()
        }
    }

    private static func width(of overlay: NotchModel.Overlay) -> CGFloat {
        switch overlay {
        case .stats: 310
        case .battery: 330
        case .volume, .output: 250
        case .tabs: 470
        case .menu: 220
        }
    }
}

/// The selected tab, sliding in from the side it was chosen from.
struct TabContainer: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        ZStack {
            content(for: model.selectedTab)
                .id(model.selectedTab)
                .transition(.tabSlide(direction: model.tabDirection))
        }
    }

    @ViewBuilder
    private func content(for tab: NotchTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .nowPlaying: NowPlayingView()
        case .timer: TimerView()
        case .shelf: ShelfView()
        case .clipboard: ClipboardView()
        case .controls: QuickSettingsView()
        case .calendar: CalendarTabView()
        case .reminders: RemindersView()
        case .todo: TodoView()
        case .notes: NotesView()
        case .focus: FocusView()
        case .calculator: CalculatorView()
        case .emoji: EmojiView()
        case .quickSearch: QuickSearchView()
        case .translate: TranslateView()
        case .launcher: LauncherView()
        case .terminal: TerminalView()
        case .prompter: PrompterView()
        case .aiUsage: AIUsageView()
        case .apps: AppsView()
        case .notifications: NotificationsView()
        }
    }
}
