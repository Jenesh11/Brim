import AppKit
import BrimCore
import Observation
import SwiftUI

/// Drives the lock-screen animation and tells the views where their windows are, so the
/// glass can line up with the wallpaper behind it.
@MainActor
@Observable
final class LockScreenPresentation {
    var isShown = false
    var isUnlocking = false
    var metrics = NotchMetrics.fallback
    var screenFrame = CGRect.zero
    var windowFrame = CGRect.zero
}

/// Brim on the lock screen, the way the photo-style lock screens work: the album art
/// becomes the wallpaper (under the system clock and password field), glass Now Playing
/// and battery cards float in the middle, and the notch shows a lock that springs open
/// when you unlock.
@MainActor
final class LockScreenController {
    private enum Role: String { case cards, pill }

    private let env: AppEnvironment
    private let presentation = LockScreenPresentation()
    private var windows: [Role: NSWindow] = [:]
    private var hideWork: DispatchWorkItem?
    private var isActive = false

    init(env: AppEnvironment) {
        self.env = env
        // Follow track changes while locked: the wallpaper becomes the new cover.
        observeContinuously { [weak self] in
            guard let self else { return }
            _ = self.env.nowPlaying.artwork
            _ = self.env.nowPlaying.hasTrack
            DispatchQueue.main.async { self.refreshWallpaper() }
        }
    }

    private var settings: AppSettings { env.settings }
    private var wallpaper: LockWallpaper { env.lockWallpaper }

    private var screen: NSScreen? {
        NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.screens.first
    }

    // MARK: Lock and unlock

    /// Sets the artwork wallpaper ahead of a lock Brim starts itself, so the lock screen
    /// comes up with it already in place.
    func prepareForLock() {
        refreshWallpaper(force: true)
    }

    @discardableResult
    func screenLocked() -> Bool {
        LockLog.write("locked — widgets \(settings.lockScreenWidgets), SkyLight \(LockScreenSpace.shared.isAvailable), music \(env.nowPlaying.hasTrack)")
        guard settings.lockScreenWidgets else { return false }
        isActive = true
        refreshWallpaper(force: true)
        show()
        if settings.lockSounds { SystemSound.play("Tink", volume: 0.4) }
        return true
    }

    @discardableResult
    func screenUnlocked() -> Bool {
        LockLog.write("unlocked")
        isActive = false
        // Your own wallpaper comes back straight away.
        wallpaper.restore()
        guard presentation.isShown else {
            hide(after: 0)
            return false
        }
        withAnimation(Motion.animation(.peek, settings)) { presentation.isUnlocking = true }
        Haptics.tap(settings, .levelChange)
        if settings.lockSounds { SystemSound.play("Pop", volume: 0.4) }
        hide(after: 0.7)
        return true
    }

    /// Shows everything on the desktop for a few seconds, without locking.
    func preview() {
        isActive = true
        refreshWallpaper(force: true)
        show()
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isActive = false
                self.wallpaper.restore()
                self.hide(after: 0)
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    /// Demo mode: the widgets over the demo stage, with the desktop left alone.
    func previewForDemo(artwork: NSImage, seconds: TimeInterval) {
        wallpaper.showPreviewOnly(artwork, style: settings.lockWallpaper, dim: settings.lockWallpaperDim)
        isActive = true
        show()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            withAnimation(Motion.animation(.peek, self.settings)) { self.presentation.isUnlocking = true }
            self.isActive = false
            self.hide(after: 0.7)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.wallpaper.clearPreview() }
        }
    }

    /// Puts the current artwork on the lock screen while locked (or about to be).
    private func refreshWallpaper(force: Bool = false) {
        guard isActive || force else { return }
        guard settings.lockScreenWidgets, settings.lockScreenMusic, settings.lockWallpaper != .off else { return }
        if let artwork = env.nowPlaying.artwork, env.nowPlaying.hasTrack {
            wallpaper.apply(artwork, style: settings.lockWallpaper, dim: settings.lockWallpaperDim)
        }
    }

    /// Development aid: renders the cards window to a PNG.
    func snapshotCards(to url: URL) {
        guard let view = windows[.cards]?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: Windows

    private func show() {
        hideWork?.cancel()
        guard let screen else { return }
        makeWindowsIfNeeded()
        presentation.metrics = NotchMetrics.of(screen, settings: settings)
        presentation.screenFrame = screen.frame
        presentation.isShown = false
        presentation.isUnlocking = false
        layout(on: screen)

        let space = LockScreenSpace.shared
        space.begin()
        for role in [Role.cards, .pill] {
            guard let window = windows[role] else { continue }
            window.sharingType = settings.hideFromScreenCapture ? .none : .readOnly
            window.alphaValue = 1
            window.ignoresMouseEvents = role == .pill
            window.orderFrontRegardless()
            space.attach(window)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            withAnimation(Motion.animation(.open, self.settings)) { self.presentation.isShown = true }
        }
    }

    private func hide(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.isActive else { return }
            withAnimation(Motion.animation(.close, self.settings)) {
                self.presentation.isShown = false
                self.presentation.isUnlocking = false
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                guard !self.isActive else { return }
                for window in self.windows.values { window.orderOut(nil) }
                LockScreenSpace.shared.end()
            }
        }
    }

    private func makeWindowsIfNeeded() {
        guard windows.isEmpty else { return }
        windows[.cards] = makeWindow(content: LockCardsView())
        windows[.pill] = makeWindow(content: LockPillView())
    }

    private func layout(on screen: NSScreen) {
        let frame = screen.frame
        let notch = NotchMetrics.of(screen, settings: settings).notchSize
        let pillSize = CGSize(width: notch.width + 260, height: notch.height + 24)
        windows[.pill]?.setFrame(NotchGeometry.topCentered(pillSize, in: frame), display: false)

        // Under the system clock, above the user picture.
        let scale = CGFloat(settings.lockCardScale)
        let size = CGSize(width: (LockCardsView.cardWidth + 60) * scale, height: 360 * scale)
        let top = frame.maxY - frame.height * 0.385 + 20 + CGFloat(settings.lockWidgetOffset)
        let cards = CGRect(x: (frame.midX - size.width / 2).rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height)
        windows[.cards]?.setFrame(cards, display: false)
        presentation.windowFrame = cards
    }

    private func makeWindow<Content: View>(content: Content) -> NSWindow {
        let window = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .screenSaver
        // Not "all spaces": the window belongs to Brim's lock-screen space only.
        window.collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.canBecomeVisibleWithoutLogin = true
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        window.hidesOnDeactivate = false

        let root = content
            .environment(env)
            .environment(env.settings)
            .environment(env.nowPlaying)
            .environment(env.battery)
            .environment(env.audio)
            .environment(env.lyrics)
            .environment(env.lockWallpaper)
            .environment(presentation)
            .environment(\.colorScheme, .dark)
        let hosting = NotchHostingView(rootView: AnyView(root))
        hosting.sizingOptions = []
        window.contentView = hosting
        return window
    }
}
