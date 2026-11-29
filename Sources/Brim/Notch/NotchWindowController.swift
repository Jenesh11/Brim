import AppKit
import BrimCore
import SwiftUI

/// Owns the notch panel and everything about the pointer: hover-to-peek, hover-to-open,
/// auto-collapse, click-outside, trackpad swipes and file drags toward the notch.
///
/// The panel is sized once to fit the open notch; SwiftUI animates the shape inside it.
/// Resizing the window per frame would stutter, so instead the panel ignores the mouse
/// whenever the pointer isn't over the notch, letting clicks fall through to the menu bar.
@MainActor
final class NotchWindowController: NSObject {
    private let env: AppEnvironment
    private let panel = NotchPanel()
    private var screen: NSScreen?
    private var monitors: [Any] = []

    private var hoverOpenWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var relayoutWork: DispatchWorkItem?

    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var isDraggingContent = false
    private var openedForDrag = false
    /// Whether the pointer has been over the open notch since it opened. Auto-collapse
    /// waits for that, so opening from a shortcut doesn't snap shut on the next twitch.
    private var pointerVisitedSinceOpen = false

    private var scrollTravel = CGSize.zero
    private var scrollGestureUsed = false
    private var lastPhase = NotchModel.Phase.closed

    private static let shadowMargin: CGFloat = 34

    private var model: NotchModel { env.notch }
    private var settings: AppSettings { env.settings }

    init(env: AppEnvironment) {
        self.env = env
        super.init()

        let root = NotchRootView()
            .environment(env)
            .environment(env.settings)
            .environment(env.notch)
            .environment(env.activities)
            .environment(env.nowPlaying)
            .environment(env.audio)
            .environment(env.battery)
            .environment(env.stats)
            .environment(env.timer)
            .environment(env.shelf)
            .environment(env.clipboard)
            .environment(env.caffeine)
            .environment(env.system)
            .environment(env.songID)
            .environment(env.calendar)
            .environment(env.lyrics)
            .environment(env.weather)
            .environment(env.capture)
            .environment(env.cleaning)
            .environment(env.privacy)
            .environment(env.permissions)
            .environment(env.reminders)
            .environment(env.todo)
            .environment(env.notes)
            .environment(env.focus)
            .environment(env.launcher)
            .environment(env.quickSearch)
            .environment(env.terminal)
            .environment(env.prompter)
            .environment(env.aiUsage)
            .environment(env.apps)
            .environment(env.notifications)
            .environment(env.emoji)
            .environment(env.calculator)
            .environment(env.demo)
        let hosting = NotchHostingView(rootView: AnyView(root))
        hosting.sizingOptions = []
        panel.contentView = hosting

        relayout()
        panel.orderFrontRegardless()
        installMonitors()

        observeContinuously { [weak self] in self?.applySettings() }
        observeContinuously { [weak self] in
            // Track only the phase; the handler runs outside tracking so it doesn't
            // subscribe to everything it happens to read.
            guard let self else { return }
            let phase = self.model.phase
            guard phase != self.lastPhase else { return }
            self.lastPhase = phase
            DispatchQueue.main.async { self.phaseChanged() }
        }

        NotificationCenter.default.addObserver(self, selector: #selector(screenParametersChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeSpaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        // Popovers from the notch (like the reminder list picker) get windows of their
        // own; keep them out of screen sharing along with the notch.
        NotificationCenter.default.addObserver(self, selector: #selector(popoverWillShow(_:)), name: NSPopover.willShowNotification, object: nil)
    }

    @objc private func popoverWillShow(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            popover.contentViewController?.view.window?.sharingType = self.panel.sharingType
        }
    }

    /// Development aid: renders the notch window to a PNG.
    func snapshot(to url: URL) {
        guard let view = panel.contentView else { return }
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    func tearDown() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        panel.orderOut(nil)
    }

    // MARK: Layout

    private func targetScreen() -> NSScreen? {
        switch settings.display {
        case .builtIn: NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.screens.first
        case .primary: NSScreen.screens.first
        }
    }

    private func relayout() {
        guard let screen = targetScreen() else { return }
        self.screen = screen
        model.metrics = NotchMetrics.of(screen, settings: settings)
        let open = model.maxOpenBodySize
        let width = max(open.width + 28, model.metrics.notchSize.width + 260) + Self.shadowMargin * 2
        let height = max(open.height, model.metrics.notchSize.height + 70) + Self.shadowMargin
        panel.setFrame(NotchGeometry.topCentered(CGSize(width: width, height: height), in: screen.frame), display: true)
    }

    /// Reads the settings that affect the window, re-running whenever they change.
    private func applySettings() {
        _ = settings.panelSize
        _ = settings.display
        _ = settings.pillWidth
        _ = settings.pillHeight
        let hideForPrompter = env.prompter.isRunning && settings.prompterHideFromSharing
        panel.sharingType = settings.hideFromScreenCapture || hideForPrompter ? .none : .readOnly
        scheduleRelayout()
    }

    private func scheduleRelayout() {
        relayoutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.relayout() }
        }
        relayoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    @objc private func screenParametersChanged() {
        scheduleRelayout()
    }

    @objc private func activeSpaceChanged() {
        panel.orderFrontRegardless()
    }

    // MARK: Hit testing

    private var shapeRect: CGRect {
        guard let screen else { return .zero }
        return NotchGeometry.topCentered(model.shapeSize, in: screen.frame)
    }

    private var hitRect: CGRect {
        var rect = model.isExpanded
            ? NotchGeometry.hitRect(for: shapeRect, horizontalSlop: 4, bottomSlop: 8)
            : NotchGeometry.hitRect(for: shapeRect, horizontalSlop: 10, bottomSlop: 8)
        rect.size.height += 2 // include the very top pixel row
        return rect
    }

    private var pointerInside: Bool {
        hitRect.contains(NSEvent.mouseLocation)
    }

    // MARK: Events

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown]
        let localMask = mask.union([.scrollWheel, .keyDown])
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: localMask, handler: { [weak self] event in
            let consumed: Bool = MainActor.assumeIsolated {
                guard let self else { return false }
                switch event.type {
                case .scrollWheel: return self.handleScroll(event)
                case .keyDown: return self.handleKey(event)
                default:
                    self.handle(event)
                    return false
                }
            }
            return consumed ? nil : event
        }) {
            monitors.append(local)
        }
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .mouseMoved:
            updateHover()
        case .leftMouseDragged:
            detectContentDrag()
            updateHover()
        case .leftMouseDown, .rightMouseDown:
            dragChangeCount = NSPasteboard(name: .drag).changeCount
            if model.isExpanded, !pointerInside {
                clickedOutside()
            } else if model.isOpen, event.window === panel, !panel.isKeyWindow {
                // Take keyboard focus only once the user clicks into the open notch, so
                // ⌘1–9 and Esc work without stealing typing from other apps on hover.
                panel.makeKey()
                DispatchQueue.main.async { self.model.focusRequest += 1 }
            }
        case .leftMouseUp:
            endContentDrag()
        default:
            break
        }
    }

    private func updateHover() {
        if NSEvent.pressedMouseButtons == 0 { isDraggingContent = false }
        let inside = pointerInside

        if model.isExpanded {
            if inside {
                pointerVisitedSinceOpen = true
                cancelCollapse()
            } else {
                scheduleCollapse()
            }
        } else {
            if !inside { model.suppressHoverOpen = false }
            if inside != model.isHovering {
                inside ? beginHover() : endHover()
            }
        }
        syncMouseInteractivity()
    }

    /// Hovering swells the notch, then (after the hover delay) opens the mini player
    /// while music plays, or the full panel otherwise.
    private func beginHover() {
        model.setHovering(true)
        Haptics.tap(settings)
        guard !model.suppressHoverOpen else { return }
        let wantsPeek = settings.peekOnHover && env.nowPlaying.isPlaying
        guard wantsPeek || settings.hoverToOpen else { return }
        hoverOpenWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.model.isHovering, self.pointerInside else { return }
                if self.settings.peekOnHover && self.env.nowPlaying.isPlaying {
                    self.model.peek()
                } else if self.settings.hoverToOpen {
                    self.model.open()
                }
            }
        }
        hoverOpenWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, settings.hoverDelay), execute: work)
    }

    private func endHover() {
        hoverOpenWork?.cancel()
        hoverOpenWork = nil
        model.setHovering(false)
    }

    private func scheduleCollapse() {
        // The mini player always folds away when the pointer leaves; the full panel
        // follows the Auto-collapse setting and the pin.
        let peeking = model.isPeeking
        guard peeking || (settings.autoCollapse && pointerVisitedSinceOpen && !model.isPinned),
              !isDraggingContent, !model.isShowingMenu, collapseWork == nil
        else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.collapseWork = nil
                guard !self.pointerInside, !self.isDraggingContent, !self.model.isShowingMenu,
                      self.model.isPeeking || !self.model.isPinned
                else { return }
                self.model.close()
            }
        }
        collapseWork = work
        let delay = peeking ? min(0.25, settings.collapseDelay) : settings.collapseDelay
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, delay), execute: work)
    }

    private func cancelCollapse() {
        collapseWork?.cancel()
        collapseWork = nil
    }

    private func clickedOutside() {
        guard !model.isShowingMenu, model.isPeeking || (settings.closeOnClickOutside && !model.isPinned) else { return }
        model.close()
    }

    /// A drag that changed the drag pasteboard is carrying content (files, text, images).
    private func detectContentDrag() {
        let count = NSPasteboard(name: .drag).changeCount
        guard count != dragChangeCount else { return }
        isDraggingContent = true
        guard settings.openShelfOnFileDrag, !model.isOpen else { return }
        let zone = NotchGeometry.hitRect(for: shapeRect, horizontalSlop: 60, bottomSlop: 46)
        if zone.contains(NSEvent.mouseLocation) {
            openedForDrag = true
            model.open(.shelf)
        }
    }

    private func endContentDrag() {
        isDraggingContent = false
        guard openedForDrag else { return }
        openedForDrag = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.model.isOpen, !self.pointerInside, !self.model.isPinned else { return }
            self.model.close()
        }
    }

    // MARK: Trackpad gestures

    /// Swipes over the notch header switch tabs; swiping down on the closed notch opens
    /// it and swiping up on the header closes it. Scrolling elsewhere is left alone so
    /// lists and strips keep scrolling normally.
    /// Returns true when the event was used as a gesture and should not scroll anything.
    private func handleScroll(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas, let screen else { return false }
        let location = NSEvent.mouseLocation
        let zone: CGRect
        if model.isOpen {
            let headerHeight = model.headerHeight + 6
            zone = CGRect(x: shapeRect.minX, y: screen.frame.maxY - headerHeight, width: shapeRect.width, height: headerHeight + 2)
        } else {
            zone = hitRect
        }
        guard zone.contains(location) else { return false }

        switch event.phase {
        case .began, .mayBegin:
            scrollTravel = .zero
            scrollGestureUsed = false
        case .ended, .cancelled:
            scrollGestureUsed = false
            return false
        default:
            break
        }
        guard !scrollGestureUsed, event.momentumPhase == [] else { return true }

        // Normalise to finger direction regardless of the natural-scrolling setting.
        let inverted = event.isDirectionInvertedFromDevice
        scrollTravel.width += inverted ? event.scrollingDeltaX : -event.scrollingDeltaX
        scrollTravel.height += inverted ? event.scrollingDeltaY : -event.scrollingDeltaY
        let threshold: CGFloat = 26
        let horizontal = abs(scrollTravel.width) > abs(scrollTravel.height)

        if model.isOpen {
            if horizontal, settings.swipeToSwitchTabs, abs(scrollTravel.width) > threshold {
                model.step(by: scrollTravel.width < 0 ? 1 : -1)
                scrollGestureUsed = true
            } else if !horizontal, settings.scrollToOpen, scrollTravel.height < -threshold, !model.isPinned {
                model.close()
                model.suppressHoverOpen = true
                scrollGestureUsed = true
            }
        } else if model.isPeeking, !horizontal, settings.scrollToOpen, scrollTravel.height < -threshold {
            model.close()
            model.suppressHoverOpen = true
            scrollGestureUsed = true
        } else if !horizontal, settings.scrollToOpen, scrollTravel.height > threshold {
            model.open()
            scrollGestureUsed = true
        }
        return true
    }

    // MARK: Keyboard

    /// Esc closes the notch; ⌘1–⌘9 switch tabs. Only while the notch has focus.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.window === panel, model.isOpen else { return false }
        if model.overlay == nil, let handler = model.keyHandlers[model.selectedTab], handler(event) {
            return true
        }
        if event.keyCode == 53 {
            if model.overlay != nil {
                model.showOverlay(nil)
            } else {
                model.close()
            }
            return true
        }
        if settings.tabShortcuts, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(digit) {
            model.selectTab(number: digit)
            return true
        }
        return false
    }

    // MARK: State sync

    private func phaseChanged() {
        cancelCollapse()
        if model.isExpanded {
            pointerVisitedSinceOpen = pointerInside
            if !model.isOpen, panel.isKeyWindow { panel.resignKey() }
        } else {
            if pointerInside { model.suppressHoverOpen = true }
            // Give up key status so typing goes back to the app underneath.
            if panel.isKeyWindow { panel.resignKey() }
        }
        syncMouseInteractivity()
    }

    private func syncMouseInteractivity() {
        let interactive = model.isExpanded || model.isHovering || isDraggingContent
        if panel.ignoresMouseEvents == interactive {
            panel.ignoresMouseEvents = !interactive
        }
    }
}
