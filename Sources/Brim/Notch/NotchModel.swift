import AppKit
import BrimCore
import Observation
import SwiftUI

/// Size and kind of the notch on the screen Brim is using.
struct NotchMetrics: Equatable {
    var notchSize: CGSize
    var hasNotch: Bool

    static let fallback = NotchMetrics(notchSize: NotchGeometry.fallbackNotchSize, hasNotch: false)

    @MainActor
    static func of(_ screen: NSScreen, settings: AppSettings) -> NotchMetrics {
        if let size = NotchGeometry.notchSize(
            screenWidth: screen.frame.width,
            safeAreaTop: screen.safeAreaInsets.top,
            leftAreaWidth: screen.auxiliaryTopLeftArea?.width,
            rightAreaWidth: screen.auxiliaryTopRightArea?.width
        ) {
            return NotchMetrics(notchSize: size, hasNotch: true)
        }
        let height = min(CGFloat(settings.pillHeight), screen.menuBarHeight + 8)
        return NotchMetrics(notchSize: CGSize(width: settings.pillWidth, height: max(24, height)), hasNotch: false)
    }
}

/// The notch's state machine — closed, peeking (the hover mini player) or open — plus
/// hover, pin, the selected tab, popovers, and every size the views animate between.
@MainActor
@Observable
final class NotchModel {
    enum Phase: Equatable {
        case closed
        case peek
        case open
    }

    /// Popovers that hang below a header control.
    enum Overlay: String, Equatable {
        case menu
        case stats
        case volume
        case battery
        case output
        case tabs

        /// Battery and volume open when the pointer rests on them.
        var opensOnHover: Bool {
            switch self {
            case .battery, .volume, .output: true
            default: false
            }
        }

        /// The header control each popover is anchored to.
        var anchor: String {
            switch self {
            case .output: "volume"
            default: rawValue
            }
        }
    }

    private(set) var phase: Phase = .closed
    private(set) var isHovering = false
    var isPinned = false
    private(set) var selectedTab: NotchTab
    /// +1 when the last tab change moved right, -1 when it moved left.
    private(set) var tabDirection: CGFloat = 1
    var overlay: Overlay?
    var isDropTargeted = false
    var metrics = NotchMetrics.fallback

    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored let activities: ActivityCenter
    /// Set after closing while the pointer is still over the notch, so hover doesn't
    /// immediately reopen it. Cleared when the pointer leaves.
    @ObservationIgnored var suppressHoverOpen = false
    /// True while a native menu from the notch is on screen; the notch stays open.
    @ObservationIgnored var isShowingMenu = false
    /// True while the pointer is over a hover popover (battery, volume).
    @ObservationIgnored var isPopoverHovered = false
    /// True while the pointer is over the header button a hover popover hangs from.
    @ObservationIgnored var isPopoverAnchorHovered = false
    /// Keyboard handlers registered by tabs (search engines, terminal keys). Called
    /// before the notch's own shortcuts while that tab is showing.
    @ObservationIgnored var keyHandlers: [NotchTab: (NSEvent) -> Bool] = [:]
    /// Bumped when a tab should grab keyboard focus (after the panel becomes key).
    var focusRequest = 0

    init(settings: AppSettings, activities: ActivityCenter) {
        self.settings = settings
        self.activities = activities
        selectedTab = settings.rememberLastTab ? settings.lastTab : settings.defaultTab
    }

    var isOpen: Bool { phase == .open }
    var isPeeking: Bool { phase == .peek }
    var isExpanded: Bool { phase != .closed }

    /// Whether anything should be drawn. On displays without a camera housing the idle
    /// pill stays invisible until hovered.
    var isVisible: Bool {
        metrics.hasNotch || isExpanded || isHovering || !activities.current.isIdle
    }

    var headerHeight: CGFloat { max(metrics.notchSize.height, 32) }

    // MARK: Geometry

    var closedLayout: ClosedLayout {
        activities.layout(for: activities.current, notchHeight: metrics.notchSize.height)
    }

    var openBodySize: CGSize {
        let size = settings.panelSize.bodySize
        // Leave room either side of the camera for the tab bar and header controls.
        return CGSize(width: max(size.width, metrics.notchSize.width + 600), height: size.height + selectedTab.extraHeight)
    }

    /// The tallest the open notch gets, for sizing its window.
    var maxOpenBodySize: CGSize {
        CGSize(width: openBodySize.width, height: settings.panelSize.bodySize.height + NotchTab.maxExtraHeight)
    }

    /// Width available to the tab bar left of the camera.
    var tabBarWidth: CGFloat {
        max(160, (openBodySize.width - 24 - metrics.notchSize.width - 16) / 2)
    }

    var peekBodySize: CGSize {
        CGSize(width: max(metrics.notchSize.width + 200, 410), height: metrics.notchSize.height + 124)
    }

    var bodySize: CGSize {
        switch phase {
        case .open:
            return openBodySize
        case .peek:
            return peekBodySize
        case .closed:
            let layout = closedLayout
            var size = CGSize(
                width: metrics.notchSize.width + layout.side * 2,
                height: metrics.notchSize.height + layout.bottom
            )
            if isHovering {
                size.width += 18
                size.height += 4
            }
            return size
        }
    }

    var topRadius: CGFloat {
        switch phase {
        case .open: return 14
        case .peek: return 12
        case .closed: return closedLayout == .zero && !isHovering ? 4 : 8
        }
    }

    var bottomRadius: CGFloat {
        switch phase {
        case .open: return 30
        case .peek: return 28
        case .closed:
            if closedLayout.bottom > 0 { return 20 }
            return min(isHovering ? 15 : 12, metrics.notchSize.height * 0.4)
        }
    }

    /// The full frame of the shape, including the flared top corners.
    var shapeSize: CGSize {
        CGSize(width: bodySize.width + topRadius * 2, height: bodySize.height)
    }

    // MARK: Transitions

    func open(_ tab: NotchTab? = nil) {
        let tabs = settings.visibleTabs
        if isOpen {
            if let tab { select(tab) }
            return
        }
        let preferred = tab ?? (settings.rememberLastTab ? settings.lastTab : settings.defaultTab)
        selectedTab = tab ?? (tabs.contains(preferred) ? preferred : (tabs.first ?? .home))
        overlay = nil
        withAnimation(Motion.animation(.open, settings)) {
            phase = .open
            isHovering = false
        }
        Haptics.tap(settings, .levelChange)
    }

    /// The hover mini player: artwork, progress and transport without the full panel.
    func peek() {
        guard phase == .closed else { return }
        withAnimation(Motion.animation(.open, settings)) {
            phase = .peek
            isHovering = false
        }
        Haptics.tap(settings)
    }

    func close() {
        guard phase != .closed else { return }
        if isOpen, settings.rememberLastTab { settings.lastTab = selectedTab }
        overlay = nil
        isDropTargeted = false
        withAnimation(Motion.animation(.close, settings)) {
            phase = .closed
        }
    }

    func toggle() {
        isOpen ? close() : open()
    }

    /// Selects a tab. Tabs hidden from the bar can still be opened from the tab menu.
    func select(_ tab: NotchTab) {
        overlay = nil
        guard tab != selectedTab else { return }
        let tabs = settings.tabOrder
        let from = tabs.firstIndex(of: selectedTab) ?? 0
        let to = tabs.firstIndex(of: tab) ?? 0
        tabDirection = to >= from ? 1 : -1
        withAnimation(Motion.animation(.content, settings)) {
            selectedTab = tab
        }
    }

    /// Moves to the next (+1) or previous (-1) tab, wrapping around.
    func step(by delta: Int) {
        let tabs = settings.visibleTabs
        guard tabs.count > 1, let index = tabs.firstIndex(of: selectedTab) else { return }
        let next = (index + delta + tabs.count) % tabs.count
        select(tabs[next])
        Haptics.tap(settings)
    }

    /// ⌘1…⌘9 pick the visible tabs in order.
    func selectTab(number: Int) {
        let tabs = settings.visibleTabs
        guard number >= 1, number <= tabs.count else { return }
        select(tabs[number - 1])
    }

    func setHovering(_ hovering: Bool) {
        guard hovering != isHovering else { return }
        withAnimation(Motion.animation(.peek, settings)) {
            isHovering = hovering
        }
    }

    func toggleOverlay(_ newOverlay: Overlay) {
        withAnimation(Motion.animation(.content, settings)) {
            overlay = overlay == newOverlay ? nil : newOverlay
        }
    }

    func showOverlay(_ newOverlay: Overlay?) {
        guard overlay != newOverlay else { return }
        withAnimation(Motion.animation(.content, settings)) {
            overlay = newOverlay
        }
    }

    func togglePin() {
        withAnimation(Motion.animation(.micro, settings)) {
            isPinned.toggle()
        }
        Haptics.tap(settings)
    }
}
