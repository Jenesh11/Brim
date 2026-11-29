import AppKit
import ApplicationServices
import Observation
import SwiftUI

/// Clean Keyboard ignores every key for a while so you can wipe the keyboard; Clean
/// Screen blacks out every display so smudges show. Both end on their own.
@MainActor
@Observable
final class CleaningService {
    private(set) var keyboardLockedUntil: Date?
    private(set) var screenCleaningUntil: Date?

    @ObservationIgnored var onKeyboardChange: ((Bool) -> Void)?
    @ObservationIgnored private var eventTap: CFMachPort?
    @ObservationIgnored private var tapSource: CFRunLoopSource?
    @ObservationIgnored private var keyboardTimer: Timer?
    @ObservationIgnored private var screenWindows: [NSWindow] = []
    @ObservationIgnored private var screenTimer: Timer?
    @ObservationIgnored private var escapeMonitor: Any?

    fileprivate static weak var current: CleaningService?

    var isKeyboardLocked: Bool { keyboardLockedUntil != nil }
    var isCleaningScreen: Bool { screenCleaningUntil != nil }

    // MARK: Keyboard

    /// Returns false when Accessibility access is needed first (a prompt is shown).
    @discardableResult
    func lockKeyboard(seconds: TimeInterval) -> Bool {
        guard !isKeyboardLocked else { return true }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else { return false }

        CleaningService.current = self
        let keyEvents: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        var mask = keyEvents.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        mask |= 1 << 14 // NX_SYSDEFINED: media and brightness keys
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    DispatchQueue.main.async { MainActor.assumeIsolated { CleaningService.current?.reenableTap() } }
                    return Unmanaged.passUnretained(event)
                }
                // ⌘⎋ ends cleaning early.
                if type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == 53, event.flags.contains(.maskCommand) {
                    DispatchQueue.main.async { MainActor.assumeIsolated { CleaningService.current?.unlockKeyboard() } }
                }
                return nil
            },
            userInfo: nil
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        tapSource = source
        keyboardLockedUntil = Date().addingTimeInterval(seconds)
        onKeyboardChange?(true)
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.unlockKeyboard() }
        }
        RunLoop.main.add(timer, forMode: .common)
        keyboardTimer = timer
        return true
    }

    func unlockKeyboard() {
        guard isKeyboardLocked else { return }
        keyboardTimer?.invalidate()
        keyboardTimer = nil
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        eventTap = nil
        tapSource = nil
        keyboardLockedUntil = nil
        onKeyboardChange?(false)
    }

    fileprivate func reenableTap() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
    }

    // MARK: Screen

    func cleanScreen(seconds: TimeInterval) {
        guard !isCleaningScreen else { return }
        let until = Date().addingTimeInterval(seconds)
        screenCleaningUntil = until
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = .screenSaver
            window.backgroundColor = .black
            window.isOpaque = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: CleanScreenView(until: until) { [weak self] in self?.endScreenCleaning() })
            window.setFrame(screen.frame, display: true)
            window.alphaValue = 0
            window.orderFrontRegardless()
            screenWindows.append(window)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            screenWindows.forEach { $0.animator().alphaValue = 1 }
        }
        NSApp.activate()
        screenWindows.first?.makeKey()
        NSCursor.hide()
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                MainActor.assumeIsolated { self?.endScreenCleaning() }
                return nil
            }
            return event
        }
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.endScreenCleaning() }
        }
        RunLoop.main.add(timer, forMode: .common)
        screenTimer = timer
    }

    func endScreenCleaning() {
        guard isCleaningScreen else { return }
        screenTimer?.invalidate()
        screenTimer = nil
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        NSCursor.unhide()
        screenCleaningUntil = nil
        let windows = screenWindows
        screenWindows.removeAll()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            windows.forEach { $0.animator().alphaValue = 0 }
        } completionHandler: {
            windows.forEach { $0.orderOut(nil) }
        }
    }
}

/// Black, with a hint that fades away. Press and hold anywhere (or Esc) to finish.
private struct CleanScreenView: View {
    let until: Date
    let finish: () -> Void
    @State private var hintVisible = true

    var body: some View {
        ZStack {
            Color.black
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 8) {
                    Text("Cleaning the screen")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                    Text("Press and hold anywhere, or press Esc, to finish · \(max(0, Int(until.timeIntervalSince(context.date).rounded())))s")
                        .font(.system(size: 14, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.white.opacity(0.55))
            }
            .opacity(hintVisible ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 1.2, perform: finish)
        .onAppear {
            withAnimation(.easeOut(duration: 1.2).delay(3)) { hintVisible = false }
        }
        .ignoresSafeArea()
    }
}
