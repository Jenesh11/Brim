import AppKit
import ApplicationServices

/// Notices every notification banner macOS shows — WhatsApp, Discord, Messages, Mail,
/// anything — the moment it appears, by watching Notification Center through
/// Accessibility. Nothing is polled: macOS tells Brim when a banner window is created.
///
/// A banner is an `AXGroup` with the subrole `AXNotificationCenterBanner`, a unique
/// identifier, a description of "App, Title, Body" and static texts identified as
/// `title`, `subtitle` and `body`. Pressing it does what clicking the banner does (opens
/// the conversation), which is how a click on the notch opens the right chat.
@MainActor
final class NotificationBannerWatcher {
    struct Banner {
        let id: String
        let appName: String
        let bundleID: String?
        let title: String
        let subtitle: String
        let body: String
        let element: AXUIElement
    }

    /// A new banner appeared.
    var onBanner: ((Banner) -> Void)?
    private(set) var isAttached = false

    private static let notificationCenterID = "com.apple.notificationcenterui"

    private var observer: AXObserver?
    private var pid: pid_t = 0
    private var seen: [String: Date] = [:]
    private var scanWork: DispatchWorkItem?
    private var retryTimer: Timer?
    private var launchObserver: NSObjectProtocol?
    private var bundleIDs: [String: String] = [:]

    func start() {
        attach()
        if launchObserver == nil {
            // Notification Center restarts now and then (and after updates); follow it.
            launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.notificationCenterID else { return }
                MainActor.assumeIsolated {
                    self?.detach()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.attach() }
                }
            }
        }
        // Until Accessibility is allowed, check back every few seconds.
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.isAttached || NSRunningApplication(processIdentifier: self.pid) == nil {
                    self.detach()
                    self.attach()
                }
            }
        }
    }

    func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        if let launchObserver { NSWorkspace.shared.notificationCenter.removeObserver(launchObserver) }
        launchObserver = nil
        detach()
    }

    /// Opens what the banner is about, if macOS is still showing it.
    @discardableResult
    static func press(_ element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    // MARK: Attaching

    private func attach() {
        guard !isAttached, AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.notificationCenterID).first
        else { return }
        pid = app.processIdentifier
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let watcher = Unmanaged<NotificationBannerWatcher>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.scheduleScan() }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let element = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var added = 0
        for name in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification] {
            if AXObserverAddNotification(created, element, name as CFString, refcon) == .success { added += 1 }
        }
        guard added > 0 else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        observer = created
        isAttached = true
        // Whatever is on screen already isn't new.
        scan(announce: false)
        Log.app.info("Watching notification banners")
    }

    private func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        isAttached = false
    }

    // MARK: Reading banners

    private func scheduleScan() {
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.scan(announce: true) }
        }
        scanWork = work
        // Layout changes arrive in a burst; read once they settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func scan(announce: Bool) {
        let app = AXUIElementCreateApplication(pid)
        var banners: [AXUIElement] = []
        var budget = 600
        for window in Self.elements(app, kAXWindowsAttribute) {
            Self.collectBanners(in: window, depth: 0, budget: &budget, into: &banners)
        }
        let now = Date()
        seen = seen.filter { now.timeIntervalSince($0.value) < 6 * 3600 }
        let fresh = banners.compactMap(parse).filter { seen[$0.id] == nil }
        for banner in fresh { seen[banner.id] = now }
        // Opening Notification Center itself lists many notifications at once: those
        // are history, not news.
        guard announce, banners.count <= 3 else { return }
        for banner in fresh { onBanner?(banner) }
    }

    private static func collectBanners(in element: AXUIElement, depth: Int, budget: inout Int, into result: inout [AXUIElement]) {
        guard depth < 10, budget > 0 else { return }
        budget -= 1
        let children = elements(element, kAXChildrenAttribute)
        if let subrole = string(element, kAXSubroleAttribute), subrole.hasPrefix("AXNotificationCenter"),
           subrole.contains("Banner") || subrole.contains("Alert") {
            // A stack of banners holds the banners themselves; a banner holds only text.
            let nested = children.contains { string($0, kAXSubroleAttribute)?.hasPrefix("AXNotificationCenter") == true }
            if !nested {
                result.append(element)
                return
            }
        }
        for child in children {
            collectBanners(in: child, depth: depth + 1, budget: &budget, into: &result)
        }
    }

    private func parse(_ element: AXUIElement) -> Banner? {
        var title = "", subtitle = "", body = ""
        var unlabeled: [String] = []
        for child in Self.elements(element, kAXChildrenAttribute) where Self.string(child, kAXRoleAttribute) == kAXStaticTextRole {
            let value = Self.string(child, kAXValueAttribute) ?? ""
            switch Self.string(child, kAXIdentifierAttribute) {
            case "title": title = value
            case "subtitle": subtitle = value
            case "body": body = value
            default: if !value.isEmpty { unlabeled.append(value) }
            }
        }
        if title.isEmpty, body.isEmpty {
            title = unlabeled.first ?? ""
            body = unlabeled.dropFirst().joined(separator: "\n")
        }
        let description = Self.string(element, kAXDescriptionAttribute) ?? ""
        guard !(title.isEmpty && body.isEmpty && description.isEmpty) else { return nil }
        let appName = Self.appName(from: description, title: title, subtitle: subtitle, body: body)
        let id = Self.string(element, kAXIdentifierAttribute).flatMap { $0.isEmpty ? nil : $0 }
            ?? "\(appName)|\(title)|\(body)"
        return Banner(
            id: id,
            appName: appName,
            bundleID: bundleID(forApp: appName),
            title: title,
            subtitle: subtitle,
            body: body,
            element: element
        )
    }

    /// "WhatsApp, Mum, See you at 7" → "WhatsApp".
    private static func appName(from description: String, title: String, subtitle: String, body: String) -> String {
        for text in [title, subtitle, body] where !text.isEmpty {
            if let range = description.range(of: ", " + text) {
                return String(description[..<range.lowerBound])
            }
        }
        return description.components(separatedBy: ", ").first ?? description
    }

    private func bundleID(forApp name: String) -> String? {
        guard !name.isEmpty else { return nil }
        if let cached = bundleIDs[name] { return cached.isEmpty ? nil : cached }
        var found = NSWorkspace.shared.runningApplications.first { $0.localizedName == name }?.bundleIdentifier
        if found == nil {
            let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                           NSHomeDirectory() + "/Applications"]
            for folder in folders {
                if let id = Bundle(path: "\(folder)/\(name).app")?.bundleIdentifier {
                    found = id
                    break
                }
            }
        }
        bundleIDs[name] = found ?? ""
        return found
    }

    // MARK: AX helpers

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }
}
