import AppKit
import BrimCore
import Carbon.HIToolbox
import Observation

/// Owns every service and controller, and wires their events together: volume and
/// battery changes become notch HUDs, the timer finishing rings, the screen locking
/// hands over to the lock-screen widgets, and so on.
@MainActor
@Observable
final class AppEnvironment {
    let settings = AppSettings()
    let nowPlaying = NowPlayingService()
    let audio = AudioService()
    let battery = BatteryService()
    let stats = SystemStatsService()
    let shelf = ShelfStore()
    let caffeine = CaffeineService()
    let system = SystemActions()
    let songID = SongIdentifier()
    let calendar = CalendarService()
    let screenLock = ScreenLockMonitor()
    let lyrics = LyricsService()
    let capture = CaptureService()
    let cleaning = CleaningService()
    let privacy = PrivacyMonitor()
    let permissions = PermissionCenter()
    let reminders = RemindersService()
    let todo = TodoStore()
    let notes = NotesService()
    let focus = FocusService()
    let calculator = CalculatorModel()
    let emoji = EmojiStore()
    let quickSearch = QuickSearchStore()
    let launcher = LauncherStore()
    let terminal = TerminalSession()
    let prompter = PrompterStore()
    let aiUsage = AIUsageService()
    let apps = AppsService()
    let notifications = NotificationsService()
    let lockWallpaper = LockWallpaper()
    let demo = DemoBus()
    let weather: WeatherService
    let timer: TimerService
    let clipboard: ClipboardService
    let activities: ActivityCenter
    let notch: NotchModel
    let updates: UpdateService

    @ObservationIgnored private var notchController: NotchWindowController?
    @ObservationIgnored private(set) var lockScreenController: LockScreenController?
    @ObservationIgnored private var statusItem: StatusItemController?
    @ObservationIgnored private var settingsWindow: SettingsWindowController?
    @ObservationIgnored private let hotKeys = HotKeyCenter()

    private enum HotKey: UInt32 {
        case toggleNotch = 1
        case clipboard = 2
    }

    init() {
        timer = TimerService(settings: settings)
        clipboard = ClipboardService(settings: settings)
        weather = WeatherService(settings: settings)
        activities = ActivityCenter(settings: settings, nowPlaying: nowPlaying, timer: timer, capture: capture, cleaning: cleaning)
        notch = NotchModel(settings: settings, activities: activities)
        updates = UpdateService(settings: settings)
    }

    private var isDemoOrSnapshot: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--demo") || arguments.contains("--snapshot") || arguments.contains("--snapshot-hud")
    }

    func start() {
        // Put the wallpaper back if Brim stopped while the album art was on the lock screen.
        lockWallpaper.recoverIfNeeded()
        system.start()
        audio.start()
        battery.start()
        nowPlaying.start()
        clipboard.start()
        calendar.start()
        screenLock.start()
        permissions.refresh()
        privacy.ignoreCameraWhile = { CameraMirror.isActive }
        privacy.setArmed(settings.cameraGuard)
        wireEvents()

        notchController = NotchWindowController(env: self)
        lockScreenController = LockScreenController(env: self)
        statusItem = StatusItemController(env: self)

        if !isDemoOrSnapshot { updates.start() }

        observeContinuously { [weak self] in self?.updateHotKeys() }
        // Always on (it's event-driven and cheap) so the Notifications tab fills even with the
        // notch popups off; `notificationActivity` decides only whether the notch shows them.
        notifications.start()
        observeContinuously { [weak self] in
            guard let self else { return }
            _ = self.settings.clipboardLimit
            self.clipboard.applyLimit()
        }

        let isDemo = ProcessInfo.processInfo.arguments.contains("--demo")
        let isSnapshot = ProcessInfo.processInfo.arguments.contains("--snapshot-hud")
        if settings.helloIntro, !isDemo, !isSnapshot {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.activities.playGreeting()
            }
        }
        // Development aid: `Brim --open calculator` opens and pins the notch on a tab.
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--open"), flag + 1 < arguments.count,
           let tab = NotchTab(rawValue: arguments[flag + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.notch.open(tab)
                self?.notch.isPinned = true
            }
        }
        // `Brim --demo [file.mov]` plays (and records) the guided tour used for the README.
        if let flag = arguments.firstIndex(of: "--demo") {
            let output = flag + 1 < arguments.count ? URL(fileURLWithPath: arguments[flag + 1]) : nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                await DemoDirector(env: self).run(recordingTo: output)
                if output != nil { NSApp.terminate(nil) }
            }
        }
        // Development aid: `Brim --test-lock-wallpaper <image>` swaps it in for six seconds.
        if let flag = arguments.firstIndex(of: "--test-lock-wallpaper"), flag + 1 < arguments.count,
           let image = NSImage(contentsOfFile: arguments[flag + 1]) {
            lockWallpaper.apply(image, style: settings.lockWallpaper, dim: settings.lockWallpaperDim)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.lockWallpaper.restore() }
        }
        // Development aid: `Brim --preview-lock` shows the lock-screen widgets on the desktop.
        if arguments.contains("--preview-lock") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.previewLockScreen() }
            if let flag = arguments.firstIndex(of: "--preview-lock"), flag + 1 < arguments.count, !arguments[flag + 1].hasPrefix("-") {
                let url = URL(fileURLWithPath: arguments[flag + 1])
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.lockScreenController?.snapshotCards(to: url) }
            }
        }
        // Development aid: `Brim --snapshot <folder>` renders every tab to PNGs and quits.
        if let flag = arguments.firstIndex(of: "--snapshot"), flag + 1 < arguments.count {
            let folder = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.notch.isPinned = true
                let environment = ProcessInfo.processInfo.environment
                let only = environment["BRIM_SNAPSHOT_TABS"]?.split(separator: ",").compactMap { NotchTab(rawValue: String($0)) }
                let wait = Double(environment["BRIM_SNAPSHOT_WAIT"] ?? "") ?? 1.6
                for tab in only ?? NotchTab.allCases {
                    if self.notch.isOpen { self.notch.select(tab) } else { self.notch.open(tab) }
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                    self.notchController?.snapshot(to: folder.appendingPathComponent("\(tab.rawValue).png"))
                }
                self.notch.toggleOverlay(.tabs)
                try? await Task.sleep(nanoseconds: 900_000_000)
                self.notchController?.snapshot(to: folder.appendingPathComponent("zz-tabs-grid.png"))
                NSApp.terminate(nil)
            }
        }
        // Development aid: `Brim --snapshot-hud <file.png> [notification|update|updated]`
        // renders a sample notice on the closed notch to a PNG and quits.
        if let flag = arguments.firstIndex(of: "--snapshot-hud"), flag + 1 < arguments.count {
            let url = URL(fileURLWithPath: arguments[flag + 1])
            let style = flag + 2 < arguments.count ? arguments[flag + 2] : "notification"
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                let samples: [String: NotchNotice] = [
                    "notification": NotchNotice(id: "sample", bundleID: "com.apple.MobileSMS", appName: "Messages", title: "Maya",
                                                body: "Running ten minutes late — save me a seat near the front? Bringing the slides."),
                    "short": NotchNotice(id: "sample-short", bundleID: "com.apple.MobileSMS", appName: "Messages", title: "Maya", body: "On my way!"),
                    "update": NotchNotice(id: "update", bundleID: Bundle.main.bundleIdentifier ?? "", appName: "Brim", title: "Brim 1.2.0 is here",
                                          body: "Downloading in the background — Brim updates itself when you take a break.", opensUpdates: true),
                ]
                self.activities.show(.notification(samples[style] ?? samples["notification"]!), duration: 30)
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                self.notchController?.snapshot(to: url)
                NSApp.terminate(nil)
            }
        }
        if !settings.hasLaunchedBefore {
            settings.hasLaunchedBefore = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.2) { [weak self] in
                self?.notch.open(.home)
            }
        }
        Log.app.info("Brim \(AppInfo.version, privacy: .public) started")
    }

    func stop() {
        cleaning.unlockKeyboard()
        cleaning.endScreenCleaning()
        capture.stopRecording()
        privacy.setArmed(false)
        clipboard.stop()
        nowPlaying.stop()
        audio.stop()
        battery.stop()
        caffeine.stop()
        screenLock.stop()
        terminal.terminate()
        lockWallpaper.restore()
        prompter.stop()
        notifications.stop()
        notchController?.tearDown()
        updates.stop()
        // A downloaded update goes in as Brim quits, ready for next time.
        updates.installOnQuit()
    }

    // MARK: Actions

    func showSettings(_ pane: SettingsPane? = nil) {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(env: self) }
        settingsWindow?.show(pane: pane)
    }

    func lockScreen() {
        notch.close()
        // Put the album art in place first, so the lock screen opens with it.
        lockScreenController?.prepareForLock()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.system.lockScreen()
        }
    }

    /// Shows the lock-screen widgets on the desktop for a few seconds, without locking.
    func previewLockScreen() {
        notch.close()
        lockScreenController?.preview()
    }

    func quit() {
        NSApp.terminate(nil)
    }

    /// Closes the notch first so tools that take over the screen don't capture it.
    func runTool(_ action: @escaping @MainActor () -> Void) {
        notch.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { action() }
    }

    func pickColor() {
        runTool { [weak self] in
            self?.system.pickColor { hex in
                self?.activities.show(.status(symbol: "eyedropper", text: hex, tint: .accent), duration: 2.4)
            }
        }
    }

    func toggleCameraGuard() {
        privacy.toggle()
        settings.cameraGuard = privacy.isArmed
        activities.show(.status(
            symbol: privacy.isArmed ? "video.badge.checkmark" : "video.slash",
            text: privacy.isArmed ? "Guard on" : "Guard off",
            tint: privacy.isArmed ? .green : .white
        ))
    }

    func cleanKeyboard() {
        notch.close()
        if !cleaning.lockKeyboard(seconds: TimeInterval(settings.cleanKeyboardSeconds)) {
            activities.show(.status(symbol: "accessibility", text: "Allow access", tint: .orange), duration: 3)
        }
    }

    func cleanScreen() {
        cleaning.cleanScreen(seconds: TimeInterval(settings.cleanScreenSeconds))
    }

    // MARK: Wiring

    private func wireEvents() {
        audio.onExternalChange = { [weak self] level, muted in
            guard let self, self.settings.volumeHUD, !self.notch.isOpen, !self.screenLock.isLocked else { return }
            self.activities.show(.volume(level: level, muted: muted))
        }

        battery.onEvent = { [weak self] event in
            guard let self, !self.screenLock.isLocked else { return }
            switch event {
            case .pluggedIn(let level, let charging):
                if self.settings.chargingActivity { self.activities.show(.charging(level: level, isCharging: charging)) }
            case .unplugged(let level):
                if self.settings.chargingActivity { self.activities.show(.unplugged(level: level)) }
            case .low(let level):
                if self.settings.batteryAlerts { self.activities.show(.batteryLow(level: level)) }
            case .full:
                if self.settings.batteryAlerts { self.activities.show(.batteryFull) }
            }
        }

        timer.onEvent = { [weak self] event, _ in
            guard let self else { return }
            switch event {
            case .countdownFinished:
                self.activities.show(.timerDone(title: "Timer finished"))
                if self.settings.timerSound { SystemSound.play("Glass", volume: 0.8) }
            case .phaseFinished(_, let next):
                let focus = next == .focus
                self.activities.show(.status(
                    symbol: focus ? "brain.head.profile" : "cup.and.saucer.fill",
                    text: focus ? "Focus" : (next == .longBreak ? "Long break" : "Break"),
                    tint: focus ? .red : .green
                ), duration: 3)
                if self.settings.timerSound { SystemSound.play(focus ? "Hero" : "Glass", volume: 0.7) }
            }
        }

        nowPlaying.onTrackChange = { [weak self] snapshot in
            guard let self, self.settings.trackChangePeek, self.settings.musicActivity,
                  snapshot.isPlaying, !self.notch.isOpen, !self.screenLock.isLocked
            else { return }
            if case .hud(let hud) = self.activities.current, hud.kind != "track" { return }
            self.activities.show(.trackChanged)
        }

        screenLock.onChange = { [weak self] locked in
            guard let self else { return }
            if locked {
                self.notch.close()
                self.lockScreenController?.screenLocked()
            } else {
                let animated = self.lockScreenController?.screenUnlocked() ?? false
                if !animated, self.settings.unlockActivity {
                    self.activities.show(.unlocked)
                }
            }
        }

        capture.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .saved(let url, let isVideo):
                if self.settings.capturesToShelf { self.shelf.add([url]) }
                self.activities.show(.status(symbol: isVideo ? "video.fill" : "photo.fill", text: self.settings.capturesToShelf ? "In Shelf" : "Saved", tint: .green), duration: 2.2)
            case .copiedText(let lines):
                self.activities.show(.status(symbol: "text.viewfinder", text: lines == 1 ? "Text copied" : "\(lines) lines", tint: .green), duration: 2.2)
            case .noText:
                self.activities.show(.status(symbol: "text.viewfinder", text: "No text", tint: .white))
            case .recordingStarted:
                Haptics.tap(self.settings, .levelChange)
            case .needsPermission:
                self.activities.show(.status(symbol: "rectangle.dashed.badge.record", text: "Allow access", tint: .orange), duration: 3)
            case .failed(let message):
                Log.app.error("Capture failed: \(message, privacy: .public)")
                self.activities.show(.status(symbol: "exclamationmark.triangle.fill", text: "Failed", tint: .orange))
            }
        }

        privacy.onChange = { [weak self] cameraStarted, micStarted in
            guard let self else { return }
            if cameraStarted {
                self.activities.show(.status(symbol: "video.fill", text: "Camera on", tint: .green), duration: 3)
                SystemSound.play("Tink", volume: 0.5)
            } else if micStarted {
                self.activities.show(.status(symbol: "mic.fill", text: "Mic on", tint: .orange), duration: 3)
            }
        }

        caffeine.onChange = { [weak self] awake in
            guard let self, !self.notch.isOpen else { return }
            self.activities.show(.status(
                symbol: awake ? "cup.and.heat.waves.fill" : "moon.zzz.fill",
                text: awake ? (self.caffeine.endsAt.map { "Until " + $0.formatted(date: .omitted, time: .shortened) } ?? "Awake") : "Sleep on",
                tint: awake ? .orange : .white
            ), duration: 1.8)
        }

        notifications.onNew = { [weak self] item in
            guard let self, self.settings.notificationActivity, !self.notch.isOpen, !self.screenLock.isLocked else { return }
            let body = [item.subtitle, item.body].filter { !$0.isEmpty }.joined(separator: " · ")
            self.activities.show(.notification(NotchNotice(
                id: item.id,
                bundleID: item.bundleID,
                appName: item.appName,
                title: item.title,
                body: body
            )))
        }

        audio.onInputMuteChange = { [weak self] muted in
            guard let self, !self.notch.isOpen else { return }
            self.activities.show(.status(
                symbol: muted ? "mic.slash.fill" : "mic.fill",
                text: muted ? "Mic muted" : "Mic on",
                tint: muted ? .red : .green
            ), duration: 1.8)
        }

        updates.isQuietMoment = { [weak self] in
            guard let self else { return false }
            guard !self.notch.isOpen, !self.screenLock.isLocked, !self.capture.isRecording,
                  !self.prompter.isRunning, !self.cleaning.isKeyboardLocked
            else { return false }
            // Away from the keyboard for a little while; longer if a shell is open in
            // the Terminal tab, since reopening ends it.
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            return idle > (self.terminal.isRunning ? 15 * 60 : 90)
        }

        updates.onEvent = { [weak self] event in
            guard let self, !self.screenLock.isLocked else { return }
            switch event {
            case .found(let release, let installsItself):
                guard !self.notch.isOpen else { return }
                self.activities.show(.notification(NotchNotice(
                    id: "update-\(release.version)",
                    bundleID: Bundle.main.bundleIdentifier ?? "",
                    appName: "Brim",
                    title: "Brim \(release.version) is here",
                    body: installsItself
                        ? "Downloading in the background — Brim updates itself when you take a break."
                        : "Click to see what's new and install it.",
                    opensUpdates: true
                )), duration: 6)
            case .installing(let release):
                self.notch.close()
                self.activities.show(.status(symbol: "arrow.triangle.2.circlepath", text: "Updating to \(release.version)", tint: .accent), duration: 3)
            case .updated(let version, let notes):
                let highlight = notes
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-*# ")) }
                    .first { !$0.isEmpty && !$0.lowercased().hasPrefix("brim") }
                self.activities.show(.notification(NotchNotice(
                    id: "updated-\(version)",
                    bundleID: Bundle.main.bundleIdentifier ?? "",
                    appName: "Brim",
                    title: "Updated to Brim \(version)",
                    body: highlight.map { String($0.prefix(110)) } ?? "Everything you've allowed is still allowed.",
                    opensUpdates: true
                )), duration: 6.5)
            }
        }

        permissions.onGranted = { [weak self] kind in
            guard let self else { return }
            switch kind {
            case .fullDiskAccess: self.notifications.refresh(announce: false)
            case .screenRecording where self.permissions.status(.screenRecording) == .needsRelaunch:
                // Settings shows "Relaunch Brim"; macOS hands Screen Recording to new launches only.
                self.showSettings(.general)
                return
            default: break
            }
            self.activities.show(.status(symbol: "checkmark.seal.fill", text: "\(kind.title) on", tint: .green), duration: 2.2)
        }

        songID.onResult = { [weak self] state in
            guard let self else { return }
            switch state {
            case .listening:
                self.activities.show(.listening)
            case .matched(let title, let artist, _):
                self.activities.show(.songFound(title: title, artist: artist))
            case .noMatch:
                self.activities.show(.status(symbol: "shazam.logo.fill", text: "No match", tint: .white))
            case .failed:
                self.activities.show(.status(symbol: "exclamationmark.triangle.fill", text: "Can't listen", tint: .orange), duration: 2.5)
            case .idle:
                self.activities.dismiss(kind: "listening")
            }
        }
    }

    private func updateHotKeys() {
        let modifiers = UInt32(controlKey | optionKey)
        if settings.toggleHotKeyEnabled {
            hotKeys.register(id: HotKey.toggleNotch.rawValue, keyCode: UInt32(kVK_ANSI_N), modifiers: modifiers) { [weak self] in
                self?.notch.toggle()
            }
        } else {
            hotKeys.unregister(id: HotKey.toggleNotch.rawValue)
        }
        if settings.clipboardHotKeyEnabled {
            hotKeys.register(id: HotKey.clipboard.rawValue, keyCode: UInt32(kVK_ANSI_V), modifiers: modifiers) { [weak self] in
                guard let self else { return }
                if self.notch.isOpen, self.notch.selectedTab == .clipboard {
                    self.notch.close()
                } else {
                    self.notch.open(.clipboard)
                }
            }
        } else {
            hotKeys.unregister(id: HotKey.clipboard.rawValue)
        }
    }
}
