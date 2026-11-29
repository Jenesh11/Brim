import AppKit

/// The menu-bar coffee cup. Click it to keep your Mac (and its display) awake — the cup
/// steams while it does. Right-click, or Control-click, for timed sessions and the rest
/// of Brim: the notch, clipboard, shelf, lock screen and settings.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let env: AppEnvironment
    private var item: NSStatusItem?

    init(env: AppEnvironment) {
        self.env = env
        super.init()
        observeContinuously { [weak self] in
            guard let self else { return }
            self.setVisible(self.env.settings.showMenuBarIcon)
        }
        observeContinuously { [weak self] in
            guard let self else { return }
            _ = self.env.caffeine.isActive
            _ = self.env.caffeine.endsAt
            self.updateIcon()
        }
    }

    private var settings: AppSettings { env.settings }
    private var caffeine: CaffeineService { env.caffeine }

    private func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.target = self
            item.button?.action = #selector(buttonClicked)
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            self.item = item
            updateIcon()
        } else if !visible, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    private func updateIcon() {
        guard let button = item?.button else { return }
        let active = caffeine.isActive
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        let image = NSImage(systemSymbolName: active ? "cup.and.heat.waves.fill" : "cup.and.saucer", accessibilityDescription: active ? "Brim — keeping your Mac awake" : "Brim")?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = true
        button.image = image
        button.toolTip = active
            ? "Keeping your Mac awake\(caffeine.endsAt.map { " until " + $0.formatted(date: .omitted, time: .shortened) } ?? "") — click to stop, right-click for more"
            : "Brim — click to keep your Mac awake, right-click for more"
    }

    // MARK: Clicks

    @objc private func buttonClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
            || event?.modifierFlags.contains(.option) == true
            || !settings.menuBarClickKeepsAwake
        if wantsMenu {
            showMenu()
        } else {
            toggleCaffeine()
        }
    }

    private func toggleCaffeine() {
        if caffeine.isActive {
            caffeine.stop()
        } else {
            caffeine.start(for: CaffeineService.Duration(rawValue: settings.caffeineDefaultMinutes) ?? .indefinitely, keepDisplayOn: settings.caffeineKeepsDisplayOn)
        }
    }

    private func showMenu() {
        guard let item, let button = item.button else { return }
        item.menu = makeMenu()
        button.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        // Detach so the next left click toggles Caffeine instead of opening the menu.
        item?.menu = nil
    }

    // MARK: Menu

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        let header = NSMenuItem(title: caffeine.isActive ? "Keeping Your Mac Awake · \(caffeine.statusText)" : "Caffeine Is Off", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let toggle = MenuAction(caffeine.isActive ? "Let Mac Sleep" : "Keep Awake", symbol: caffeine.isActive ? "moon.zzz" : "cup.and.heat.waves.fill", key: "") { [weak self] in
            self?.toggleCaffeine()
        }
        menu.addItem(toggle)

        let durations = NSMenu()
        for duration in CaffeineService.Duration.allCases {
            durations.addItem(MenuAction(duration.title, key: "") { [weak self] in
                guard let self else { return }
                self.caffeine.start(for: duration, keepDisplayOn: self.settings.caffeineKeepsDisplayOn)
            })
        }
        let durationItem = NSMenuItem(title: "Keep Awake For", action: nil, keyEquivalent: "")
        durationItem.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        durationItem.submenu = durations
        menu.addItem(durationItem)

        menu.addItem(MenuAction("Keep the Display On Too", symbol: "display", key: "", checked: settings.caffeineKeepsDisplayOn) { [weak self] in
            guard let self else { return }
            self.settings.caffeineKeepsDisplayOn.toggle()
            if self.caffeine.isActive {
                self.caffeine.start(for: .indefinitely, keepDisplayOn: self.settings.caffeineKeepsDisplayOn)
            }
        })
        menu.addItem(.separator())

        menu.addItem(MenuAction("Open Brim", symbol: "rectangle.topthird.inset.filled", key: "n", modifiers: [.control, .option]) { [weak self] in self?.env.notch.toggle() })
        menu.addItem(MenuAction("Clipboard History", symbol: "doc.on.clipboard", key: "v", modifiers: [.control, .option]) { [weak self] in self?.env.notch.open(.clipboard) })
        menu.addItem(MenuAction("Shelf", symbol: "tray.full", key: "") { [weak self] in self?.env.notch.open(.shelf) })
        menu.addItem(.separator())
        menu.addItem(MenuAction("Lock Screen", symbol: "lock", key: "") { [weak self] in self?.env.lockScreen() })
        menu.addItem(MenuAction("Preview Lock Screen", symbol: "lock.display", key: "") { [weak self] in self?.env.previewLockScreen() })
        menu.addItem(.separator())
        menu.addItem(MenuAction("Settings…", symbol: "gearshape", key: ",") { [weak self] in self?.env.showSettings() })
        menu.addItem(MenuAction("About Brim", symbol: "info.circle", key: "") { [weak self] in self?.env.showSettings(.about) })
        if case .ready(let release) = env.updates.phase {
            menu.addItem(MenuAction("Restart to Update to \(release.version)", symbol: "arrow.triangle.2.circlepath", key: "") { [weak self] in
                self?.env.updates.install()
            })
        } else {
            menu.addItem(MenuAction("Check for Updates…", symbol: "arrow.down.circle", key: "") { [weak self] in
                self?.env.updates.check(userInitiated: true)
                self?.env.showSettings(.about)
            })
        }
        menu.addItem(.separator())
        menu.addItem(MenuAction("Quit Brim", symbol: "power", key: "q") { [weak self] in self?.env.quit() })
        return menu
    }
}
