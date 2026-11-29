import Foundation
import Observation

/// Every user preference, persisted to `UserDefaults` as soon as it changes.
/// Views read it through the SwiftUI environment; AppKit code observes it with
/// `withObservationTracking`.
@MainActor
@Observable
final class AppSettings {
    // MARK: General

    var showMenuBarIcon: Bool = Prefs.value("showMenuBarIcon", true) { didSet { Prefs.set(showMenuBarIcon, "showMenuBarIcon") } }
    var display: DisplayChoice = Prefs.choice("display", .builtIn) { didSet { Prefs.set(display.rawValue, "display") } }
    /// Off by default: screen sharing, recordings and screenshots leave the notch out,
    /// so people watching your screen don't see it. (A new key, so earlier builds'
    /// "hide from screen recordings: off" doesn't carry over.)
    var showInScreenSharing: Bool = Prefs.value("showInScreenSharing", false) { didSet { Prefs.set(showInScreenSharing, "showInScreenSharing") } }
    var hideFromScreenCapture: Bool {
        get { !showInScreenSharing }
        set { showInScreenSharing = !newValue }
    }
    var hapticFeedback: Bool = Prefs.value("hapticFeedback", true) { didSet { Prefs.set(hapticFeedback, "hapticFeedback") } }
    var toggleHotKeyEnabled: Bool = Prefs.value("toggleHotKeyEnabled", true) { didSet { Prefs.set(toggleHotKeyEnabled, "toggleHotKeyEnabled") } }
    var clipboardHotKeyEnabled: Bool = Prefs.value("clipboardHotKeyEnabled", true) { didSet { Prefs.set(clipboardHotKeyEnabled, "clipboardHotKeyEnabled") } }
    var hasLaunchedBefore: Bool = Prefs.value("hasLaunchedBefore", false) { didSet { Prefs.set(hasLaunchedBefore, "hasLaunchedBefore") } }
    var helloIntro: Bool = Prefs.value("helloIntro", true) { didSet { Prefs.set(helloIntro, "helloIntro") } }
    var timeFormat: TimeFormat = Prefs.choice("timeFormat", .system) { didSet { Prefs.set(timeFormat.rawValue, "timeFormat") } }
    var tabShortcuts: Bool = Prefs.value("tabShortcuts", true) { didSet { Prefs.set(tabShortcuts, "tabShortcuts") } }
    /// Clicking the menu-bar cup keeps the Mac awake (right-click opens the menu).
    var menuBarClickKeepsAwake: Bool = Prefs.value("menuBarClickKeepsAwake", true) { didSet { Prefs.set(menuBarClickKeepsAwake, "menuBarClickKeepsAwake") } }
    var caffeineKeepsDisplayOn: Bool = Prefs.value("caffeineKeepsDisplayOn", true) { didSet { Prefs.set(caffeineKeepsDisplayOn, "caffeineKeepsDisplayOn") } }
    /// Look for a new release on GitHub every few hours.
    var checkForUpdates: Bool = Prefs.value("checkForUpdates", true) { didSet { Prefs.set(checkForUpdates, "checkForUpdates") } }
    /// Download new releases in the background and install them at a quiet moment.
    var autoInstallUpdates: Bool = Prefs.value("autoInstallUpdates", true) { didSet { Prefs.set(autoInstallUpdates, "autoInstallUpdates") } }
    /// How long a click keeps the Mac awake, in minutes; 0 is until you click again.
    var caffeineDefaultMinutes: Int = Prefs.value("caffeineDefaultMinutes", 0) { didSet { Prefs.set(caffeineDefaultMinutes, "caffeineDefaultMinutes") } }

    // MARK: Home

    var homeCardOrder: [HomeCard] = Prefs.ordered("homeCardOrder", HomeCard.defaultOrder) { didSet { Prefs.set(homeCardOrder, "homeCardOrder") } }
    var hiddenHomeCards: Set<HomeCard> = Set(Prefs.value("hiddenHomeCards", ["device", "timer"]).compactMap(HomeCard.init(rawValue:))) {
        didSet { Prefs.set(hiddenHomeCards.map(\.rawValue), "hiddenHomeCards") }
    }
    var weatherUnit: WeatherUnit = Prefs.choice("weatherUnit", WeatherUnit.localeDefault) { didSet { Prefs.set(weatherUnit.rawValue, "weatherUnit") } }
    var weatherUsesCurrentLocation: Bool = Prefs.value("weatherUsesCurrentLocation", false) { didSet { Prefs.set(weatherUsesCurrentLocation, "weatherUsesCurrentLocation") } }
    var weatherPlace: WeatherService.Place? = Prefs.decoded("weatherPlace") { didSet { Prefs.encode(weatherPlace, "weatherPlace") } }

    // MARK: Now Playing

    var peekOnHover: Bool = Prefs.value("peekOnHover", true) { didSet { Prefs.set(peekOnHover, "peekOnHover") } }
    var syncedLyrics: Bool = Prefs.value("syncedLyrics", true) { didSet { Prefs.set(syncedLyrics, "syncedLyrics") } }
    var showFavoriteButton: Bool = Prefs.value("showFavoriteButton", true) { didSet { Prefs.set(showFavoriteButton, "showFavoriteButton") } }

    // MARK: Tools

    var cameraGuard: Bool = Prefs.value("cameraGuard", false) { didSet { Prefs.set(cameraGuard, "cameraGuard") } }
    var capturesToShelf: Bool = Prefs.value("capturesToShelf", true) { didSet { Prefs.set(capturesToShelf, "capturesToShelf") } }
    var cleanKeyboardSeconds: Int = Prefs.value("cleanKeyboardSeconds", 60) { didSet { Prefs.set(cleanKeyboardSeconds, "cleanKeyboardSeconds") } }
    var cleanScreenSeconds: Int = Prefs.value("cleanScreenSeconds", 60) { didSet { Prefs.set(cleanScreenSeconds, "cleanScreenSeconds") } }

    // MARK: Appearance

    var motionProfile: MotionProfile = Prefs.choice("motionProfile", .calm) { didSet { Prefs.set(motionProfile.rawValue, "motionProfile") } }
    /// Multiplies every animation's speed. 1 is normal.
    var animationSpeed: Double = Prefs.value("animationSpeed", 1.0) { didSet { Prefs.set(animationSpeed, "animationSpeed") } }
    var panelSize: PanelSize = Prefs.choice("panelSize", .regular) { didSet { Prefs.set(panelSize.rawValue, "panelSize") } }
    var artworkGlow: Bool = Prefs.value("artworkGlow", true) { didSet { Prefs.set(artworkGlow, "artworkGlow") } }
    var tintWithArtwork: Bool = Prefs.value("tintWithArtwork", true) { didSet { Prefs.set(tintWithArtwork, "tintWithArtwork") } }
    var showVisualizer: Bool = Prefs.value("showVisualizer", true) { didSet { Prefs.set(showVisualizer, "showVisualizer") } }
    var showShadow: Bool = Prefs.value("showShadow", true) { didSet { Prefs.set(showShadow, "showShadow") } }
    /// Closed pill size on displays without a camera housing.
    var pillWidth: Double = Prefs.value("pillWidth", 190.0) { didSet { Prefs.set(pillWidth, "pillWidth") } }
    var pillHeight: Double = Prefs.value("pillHeight", 30.0) { didSet { Prefs.set(pillHeight, "pillHeight") } }
    var notchMaterial: NotchMaterial = Prefs.choice("notchMaterial", .black) { didSet { Prefs.set(notchMaterial.rawValue, "notchMaterial") } }
    /// How dark the glass is tinted, 0 (clear) to 1 (almost black). Keeps white text legible.
    var glassTint: Double = Prefs.value("glassTint", 0.38) { didSet { Prefs.set(glassTint, "glassTint") } }
    /// Keeps the closed notch solid black so it still blends with the camera housing.
    var glassKeepsClosedBlack: Bool = Prefs.value("glassKeepsClosedBlack", true) { didSet { Prefs.set(glassKeepsClosedBlack, "glassKeepsClosedBlack") } }
    /// A bright rim of light along the glass edge.
    var glassRim: Bool = Prefs.value("glassRim", true) { didSet { Prefs.set(glassRim, "glassRim") } }

    // MARK: Behavior

    var hoverToOpen: Bool = Prefs.value("hoverToOpen", true) { didSet { Prefs.set(hoverToOpen, "hoverToOpen") } }
    var hoverDelay: Double = Prefs.value("hoverDelay", 0.12) { didSet { Prefs.set(hoverDelay, "hoverDelay") } }
    var autoCollapse: Bool = Prefs.value("autoCollapse", true) { didSet { Prefs.set(autoCollapse, "autoCollapse") } }
    var collapseDelay: Double = Prefs.value("collapseDelay", 0.35) { didSet { Prefs.set(collapseDelay, "collapseDelay") } }
    var closeOnClickOutside: Bool = Prefs.value("closeOnClickOutside", true) { didSet { Prefs.set(closeOnClickOutside, "closeOnClickOutside") } }
    var swipeToSwitchTabs: Bool = Prefs.value("swipeToSwitchTabs", true) { didSet { Prefs.set(swipeToSwitchTabs, "swipeToSwitchTabs") } }
    var scrollToOpen: Bool = Prefs.value("scrollToOpen", true) { didSet { Prefs.set(scrollToOpen, "scrollToOpen") } }
    var openShelfOnFileDrag: Bool = Prefs.value("openShelfOnFileDrag", true) { didSet { Prefs.set(openShelfOnFileDrag, "openShelfOnFileDrag") } }
    var rememberLastTab: Bool = Prefs.value("rememberLastTab", true) { didSet { Prefs.set(rememberLastTab, "rememberLastTab") } }
    var defaultTab: NotchTab = Prefs.choice("defaultTab", .home) { didSet { Prefs.set(defaultTab.rawValue, "defaultTab") } }
    var lastTab: NotchTab = Prefs.choice("lastTab", .home) { didSet { Prefs.set(lastTab.rawValue, "lastTab") } }

    // MARK: Tabs

    var tabOrder: [NotchTab] = Prefs.ordered("tabOrder", NotchTab.allCases) { didSet { Prefs.set(tabOrder, "tabOrder") } }
    var hiddenTabs: Set<NotchTab> = AppSettings.initialHiddenTabs() {
        didSet { Prefs.set(hiddenTabs.map(\.rawValue), "hiddenTabs") }
    }

    // MARK: Live activities

    var musicActivity: Bool = Prefs.value("musicActivity", true) { didSet { Prefs.set(musicActivity, "musicActivity") } }
    var trackChangePeek: Bool = Prefs.value("trackChangePeek", true) { didSet { Prefs.set(trackChangePeek, "trackChangePeek") } }
    var timerActivity: Bool = Prefs.value("timerActivity", true) { didSet { Prefs.set(timerActivity, "timerActivity") } }
    var chargingActivity: Bool = Prefs.value("chargingActivity", true) { didSet { Prefs.set(chargingActivity, "chargingActivity") } }
    var batteryAlerts: Bool = Prefs.value("batteryAlerts", true) { didSet { Prefs.set(batteryAlerts, "batteryAlerts") } }
    var volumeHUD: Bool = Prefs.value("volumeHUD", true) { didSet { Prefs.set(volumeHUD, "volumeHUD") } }
    var unlockActivity: Bool = Prefs.value("unlockActivity", true) { didSet { Prefs.set(unlockActivity, "unlockActivity") } }

    // MARK: Timer

    var timerSound: Bool = Prefs.value("timerSound", true) { didSet { Prefs.set(timerSound, "timerSound") } }
    var timerPresets: [Int] = Prefs.value("timerPresets", [1, 5, 10, 15, 25, 45]) { didSet { Prefs.set(timerPresets, "timerPresets") } }
    var pomodoroFocusMinutes: Int = Prefs.value("pomodoroFocusMinutes", 25) { didSet { Prefs.set(pomodoroFocusMinutes, "pomodoroFocusMinutes") } }
    var pomodoroShortBreakMinutes: Int = Prefs.value("pomodoroShortBreakMinutes", 5) { didSet { Prefs.set(pomodoroShortBreakMinutes, "pomodoroShortBreakMinutes") } }
    var pomodoroLongBreakMinutes: Int = Prefs.value("pomodoroLongBreakMinutes", 15) { didSet { Prefs.set(pomodoroLongBreakMinutes, "pomodoroLongBreakMinutes") } }
    var pomodoroSessions: Int = Prefs.value("pomodoroSessions", 4) { didSet { Prefs.set(pomodoroSessions, "pomodoroSessions") } }
    var pomodoroAutoStart: Bool = Prefs.value("pomodoroAutoStart", true) { didSet { Prefs.set(pomodoroAutoStart, "pomodoroAutoStart") } }

    // MARK: Shelf

    var shelfRemoveAfterDragOut: Bool = Prefs.value("shelfRemoveAfterDragOut", false) { didSet { Prefs.set(shelfRemoveAfterDragOut, "shelfRemoveAfterDragOut") } }

    // MARK: Clipboard

    var clipboardEnabled: Bool = Prefs.value("clipboardEnabled", true) { didSet { Prefs.set(clipboardEnabled, "clipboardEnabled") } }
    var clipboardLimit: Int = Prefs.value("clipboardLimit", 100) { didSet { Prefs.set(clipboardLimit, "clipboardLimit") } }
    var clipboardCaptureImages: Bool = Prefs.value("clipboardCaptureImages", true) { didSet { Prefs.set(clipboardCaptureImages, "clipboardCaptureImages") } }
    var clipboardIgnoreConcealed: Bool = Prefs.value("clipboardIgnoreConcealed", true) { didSet { Prefs.set(clipboardIgnoreConcealed, "clipboardIgnoreConcealed") } }
    var clipboardExcludedApps: [String] = Prefs.value("clipboardExcludedApps", AppSettings.defaultExcludedApps) {
        didSet { Prefs.set(clipboardExcludedApps, "clipboardExcludedApps") }
    }

    // MARK: Quick Settings

    var quickToggleOrder: [QuickToggle] = Prefs.ordered("quickToggleOrder", QuickToggle.defaultOrder) { didSet { Prefs.set(quickToggleOrder, "quickToggleOrder") } }
    var hiddenQuickToggles: Set<QuickToggle> = Set(Prefs.value("hiddenQuickToggles", [String]()).compactMap(QuickToggle.init(rawValue:))) {
        didSet { Prefs.set(hiddenQuickToggles.map(\.rawValue), "hiddenQuickToggles") }
    }

    // MARK: Lock screen

    var lockScreenWidgets: Bool = Prefs.value("lockScreenWidgets", true) { didSet { Prefs.set(lockScreenWidgets, "lockScreenWidgets") } }
    var lockScreenMusic: Bool = Prefs.value("lockScreenMusic", true) { didSet { Prefs.set(lockScreenMusic, "lockScreenMusic") } }
    var lockScreenBattery: Bool = Prefs.value("lockScreenBattery", false) { didSet { Prefs.set(lockScreenBattery, "lockScreenBattery") } }
    var lockSounds: Bool = Prefs.value("lockSounds", false) { didSet { Prefs.set(lockSounds, "lockSounds") } }
    /// Moves the lock-screen media card up (positive) or down, in points.
    var lockWidgetOffset: Double = Prefs.value("lockWidgetOffset", 0.0) { didSet { Prefs.set(lockWidgetOffset, "lockWidgetOffset") } }
    /// Fills the lock screen with the album art while music plays.
    var lockWallpaper: LockWallpaperStyle = Prefs.choice("lockWallpaper", .artwork) { didSet { Prefs.set(lockWallpaper.rawValue, "lockWallpaper") } }
    var lockWallpaperDim: Double = Prefs.value("lockWallpaperDim", 0.08) { didSet { Prefs.set(lockWallpaperDim, "lockWallpaperDim") } }
    /// The media card is Liquid Glass (otherwise a dark frosted card).
    var lockGlassCard: Bool = Prefs.value("lockGlassCard", true) { didSet { Prefs.set(lockGlassCard, "lockGlassCard") } }
    /// Brim draws its own clock while the artwork wallpaper covers the system one.
    var lockShowClock: Bool = Prefs.value("lockShowClock", true) { didSet { Prefs.set(lockShowClock, "lockShowClock") } }
    /// A glass battery card under Now Playing.
    var lockBatteryCard: Bool = Prefs.value("lockBatteryCard", true) { didSet { Prefs.set(lockBatteryCard, "lockBatteryCard") } }
    var lockShowLyrics: Bool = Prefs.value("lockShowLyrics", false) { didSet { Prefs.set(lockShowLyrics, "lockShowLyrics") } }
    var lockCardScale: Double = Prefs.value("lockCardScale", 1.0) { didSet { Prefs.set(lockCardScale, "lockCardScale") } }

    // MARK: Extras

    var notificationActivity: Bool = Prefs.value("notificationActivity", true) { didSet { Prefs.set(notificationActivity, "notificationActivity") } }
    /// The Notifications tab's nudge to add Full Disk Access for history.
    var notificationHistoryHint: Bool = Prefs.value("notificationHistoryHint", true) { didSet { Prefs.set(notificationHistoryHint, "notificationHistoryHint") } }
    var searchEngine: String = Prefs.value("searchEngine", "google") { didSet { Prefs.set(searchEngine, "searchEngine") } }
    var translateTarget: String = Prefs.value("translateTarget", Locale.current.language.languageCode?.identifier == "en" ? "es" : "en") { didSet { Prefs.set(translateTarget, "translateTarget") } }
    var translateSource: String = Prefs.value("translateSource", "") { didSet { Prefs.set(translateSource, "translateSource") } }
    /// "online" (instant, no downloads) or "device" (Apple's on-device models).
    var translateEngine: String = Prefs.value("translateEngine", "online") { didSet { Prefs.set(translateEngine, "translateEngine") } }
    var prompterWPM: Int = Prefs.value("prompterWPM", 150) { didSet { Prefs.set(prompterWPM, "prompterWPM") } }
    var prompterFontSize: Double = Prefs.value("prompterFontSize", 22.0) { didSet { Prefs.set(prompterFontSize, "prompterFontSize") } }
    var prompterHideFromSharing: Bool = Prefs.value("prompterHideFromSharing", true) { didSet { Prefs.set(prompterHideFromSharing, "prompterHideFromSharing") } }
    var emojiSkinTone: Int = Prefs.value("emojiSkinTone", 0) { didSet { Prefs.set(emojiSkinTone, "emojiSkinTone") } }
    var terminalShell: String = Prefs.value("terminalShell", ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh") { didSet { Prefs.set(terminalShell, "terminalShell") } }

    // MARK: Derived

    var visibleTabs: [NotchTab] {
        let tabs = tabOrder.filter { !hiddenTabs.contains($0) }
        return tabs.isEmpty ? [.home] : tabs
    }

    var visibleQuickToggles: [QuickToggle] {
        quickToggleOrder.filter { !hiddenQuickToggles.contains($0) }
    }

    var visibleHomeCards: [HomeCard] {
        Array(homeCardOrder.filter { !hiddenHomeCards.contains($0) }.prefix(HomeCard.maximumVisible))
    }

    func setHomeCard(_ card: HomeCard, visible: Bool) {
        if visible {
            guard visibleHomeCards.count < HomeCard.maximumVisible else { return }
            hiddenHomeCards.remove(card)
        } else if visibleHomeCards.count > 1 {
            hiddenHomeCards.insert(card)
        }
    }

    func setTab(_ tab: NotchTab, visible: Bool) {
        if visible {
            hiddenTabs.remove(tab)
        } else if visibleTabs.count > 1 {
            hiddenTabs.insert(tab)
        }
    }

    func setQuickToggle(_ toggle: QuickToggle, visible: Bool) {
        if visible {
            hiddenQuickToggles.remove(toggle)
        } else if visibleQuickToggles.count > 1 {
            hiddenQuickToggles.insert(toggle)
        }
    }

    /// Removes every saved preference. The next launch starts from defaults.
    func resetAll() {
        if let domain = Bundle.main.bundleIdentifier {
            Prefs.store.removePersistentDomain(forName: domain)
        }
    }

    /// Tabs added in a newer version start out of the tab bar (in the all-tabs grid),
    /// so an update never crowds the header.
    private static func initialHiddenTabs() -> Set<NotchTab> {
        var hidden = Set(Prefs.value("hiddenTabs", [String]()).compactMap(NotchTab.init(rawValue:)))
        let seen = Set(Prefs.value("seenTabs", [String]()))
        for tab in NotchTab.allCases where !NotchTab.barDefaults.contains(tab) && !seen.contains(tab.rawValue) {
            hidden.insert(tab)
        }
        Prefs.set(NotchTab.allCases.map(\.rawValue), "seenTabs")
        Prefs.set(hidden.map(\.rawValue), "hiddenTabs")
        return hidden
    }

    static let defaultExcludedApps = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.lastpass.LastPass",
        "com.dashlane.dashlanephonefinal",
    ]
}
