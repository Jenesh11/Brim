import AppKit
import Observation
import SwiftUI

enum SettingsGroup: Int, CaseIterable, Identifiable {
    case main
    case notch
    case media
    case productivity
    case info

    var id: Int { rawValue }

    var title: String? {
        switch self {
        case .main: nil
        case .notch: "Notch"
        case .media: "Media & Info"
        case .productivity: "Productivity"
        case .info: "Brim"
        }
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case appearance
    case behavior
    case popups
    case tools
    case tabs
    case home
    case lockScreen
    case gestures
    case nowPlaying
    case weatherCalendar
    case systemStats
    case timer
    case shelf
    case clipboard
    case quickSettings
    case about

    var id: String { rawValue }

    var group: SettingsGroup {
        switch self {
        case .general, .appearance, .behavior, .popups, .tools: .main
        case .tabs, .home, .lockScreen, .gestures: .notch
        case .nowPlaying, .weatherCalendar, .systemStats: .media
        case .timer, .shelf, .clipboard, .quickSettings: .productivity
        case .about: .info
        }
    }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .behavior: "Behavior"
        case .popups: "Popups"
        case .tools: "Tools"
        case .tabs: "Tabs"
        case .home: "Home"
        case .lockScreen: "Lock Screen"
        case .gestures: "Gestures & Keys"
        case .nowPlaying: "Now Playing"
        case .weatherCalendar: "Weather & Calendar"
        case .systemStats: "System Stats"
        case .timer: "Timer"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .quickSettings: "Quick Settings"
        case .about: "About"
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Startup, permissions, the menu bar, time format and the display Brim uses."
        case .appearance: "How the notch looks and moves — black or Liquid Glass, springs, size, glow and shadow."
        case .behavior: "Opening on hover, the mini player, closing, and which tab opens first."
        case .popups: "Live activities on the closed notch: music, timers, volume, battery and privacy."
        case .tools: "Screenshots, text capture, recording, Camera Guard and cleaning mode."
        case .tabs: "Choose the tabs in the notch and their order."
        case .home: "The cards on the Home tab."
        case .lockScreen: "Brim on the lock screen: your battery in the notch, and a glass Now Playing card over the album art."
        case .gestures: "Trackpad swipes over the notch and keyboard shortcuts."
        case .nowPlaying: "The mini player, synced lyrics, favourites and music on the closed notch."
        case .weatherCalendar: "Where the weather is for, its units, and calendar access."
        case .systemStats: "Units and the process list in the stats popover."
        case .timer: "Timer presets, sounds and Pomodoro focus sessions."
        case .shelf: "Files parked on the notch."
        case .clipboard: "Clipboard history, its size, and what stays private."
        case .quickSettings: "The switches in the Quick Settings tab."
        case .about: "Version, updates, data and diagnostics."
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "paintbrush.fill"
        case .behavior: "cursorarrow.motionlines"
        case .popups: "bell.badge.fill"
        case .tools: "wrench.and.screwdriver.fill"
        case .tabs: "rectangle.3.group.fill"
        case .home: "house.fill"
        case .lockScreen: "lock.display"
        case .gestures: "hand.draw.fill"
        case .nowPlaying: "music.note"
        case .weatherCalendar: "cloud.sun.fill"
        case .systemStats: "gauge.with.dots.needle.50percent"
        case .timer: "timer"
        case .shelf: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .quickSettings: "switch.2"
        case .about: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .appearance: .purple
        case .behavior: .blue
        case .popups: .red
        case .tools: .teal
        case .tabs: .indigo
        case .home: .mint
        case .lockScreen: .blue
        case .gestures: .pink
        case .nowPlaying: .red
        case .weatherCalendar: .cyan
        case .systemStats: .green
        case .timer: .orange
        case .shelf: .teal
        case .clipboard: .purple
        case .quickSettings: .cyan
        case .about: .gray
        }
    }

    /// Extra words the sidebar search matches.
    var keywords: String {
        switch self {
        case .general: "login startup permissions access allow relaunch full disk menu bar icon display screen recording sharing share zoom meet discord facetime hide show time format 12 24 hello intro haptic"
        case .appearance: "motion spring snappy calm bouncy gentle speed size shadow glow tint equaliser visualizer pill liquid glass material transparent clear black"
        case .behavior: "hover peek mini player open close collapse delay click outside drag shelf default tab"
        case .popups: "live activities volume hud charging battery unlock song banner timer camera guard microphone notifications mirror"
        case .tools: "screenshot capture element text ocr record recording clean keyboard screen camera guard"
        case .tabs: "tabs order hide show calendar reminders todo notes focus calculator emoji search translate launcher terminal teleprompter prompter ai usage claude codex apps updates cleaner notifications"
        case .home: "cards weather camera up next calendar battery timer"
        case .lockScreen: "lock screen widgets music battery sounds wallpaper artwork album clock glass lyrics"
        case .gestures: "swipe trackpad shortcut keyboard hotkey command"
        case .nowPlaying: "music lyrics synced favorite heart spotify mini player artwork"
        case .weatherCalendar: "weather location city celsius fahrenheit calendar events"
        case .systemStats: "cpu temperature memory disk network processes"
        case .timer: "pomodoro focus break presets sound"
        case .shelf: "files drop airdrop"
        case .clipboard: "history copy paste pinned private password excluded"
        case .quickSettings: "switches caffeine mute dark mode"
        case .about: "version update updates automatic install download github release new reset data diagnostics"
        }
    }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return true }
        return "\(title) \(subtitle) \(keywords)".lowercased().contains(needle)
    }
}

@MainActor
@Observable
final class SettingsNavigation {
    var pane: SettingsPane? = .general
    var query = ""
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let env: AppEnvironment
    private let navigation = SettingsNavigation()
    private var window: NSWindow?

    init(env: AppEnvironment) {
        self.env = env
        super.init()
    }

    func show(pane: SettingsPane?) {
        if let pane {
            navigation.pane = pane
            navigation.query = ""
        }
        env.permissions.refresh()
        if window == nil { window = makeWindow() }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let root = SettingsRootView()
            .environment(env)
            .environment(env.settings)
            .environment(env.clipboard)
            .environment(env.shelf)
            .environment(env.nowPlaying)
            .environment(env.notch)
            .environment(env.weather)
            .environment(env.calendar)
            .environment(env.permissions)
            .environment(env.updates)
            .environment(env.activities)
            .environment(navigation)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Brim Settings"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isRestorable = false
        let controller = NSHostingController(rootView: root)
        // The window owns its size. Letting SwiftUI drive it makes a scroll view with
        // flexible width re-measure the window every frame.
        controller.sizingOptions = []
        window.contentViewController = controller
        window.setContentSize(NSSize(width: 860, height: 620))
        window.contentMinSize = NSSize(width: 720, height: 480)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("BrimSettingsWindow")
        window.center()
        window.delegate = self
        return window
    }

    func windowDidBecomeKey(_ notification: Notification) {
        env.permissions.refresh()
    }
}

struct SettingsRootView: View {
    @Environment(SettingsNavigation.self) private var navigation
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        @Bindable var navigation = navigation
        NavigationSplitView {
            VStack(spacing: 0) {
                SidebarSearch(text: $navigation.query)
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
                List(selection: $navigation.pane) {
                    ForEach(SettingsGroup.allCases) { group in
                        let panes = SettingsPane.allCases.filter { $0.group == group && $0.matches(navigation.query) }
                        if !panes.isEmpty {
                            Section {
                                ForEach(panes) { pane in
                                    NavigationLink(value: pane) { SidebarRow(pane: pane) }
                                }
                            } header: {
                                if let title = group.title { Text(title) }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                Divider()
                Button { env.quit() } label: {
                    Label {
                        Text("Quit Brim")
                    } icon: {
                        Image(systemName: "power")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.gray.gradient))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 220, max: 260)
            .onChange(of: navigation.query) { _, query in
                if let current = navigation.pane, !current.matches(query) {
                    navigation.pane = SettingsPane.allCases.first { $0.matches(query) } ?? current
                }
            }
        } detail: {
            let pane = navigation.pane ?? .general
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pane.title).font(.system(size: 26, weight: .bold))
                        Text(pane.subtitle).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                    paneContent(pane)
                }
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 24)
            }
            .id(pane)
        }
    }

    @ViewBuilder
    private func paneContent(_ pane: SettingsPane) -> some View {
        switch pane {
        case .general: GeneralPane()
        case .appearance: AppearancePane()
        case .behavior: BehaviorPane()
        case .popups: ActivitiesPane()
        case .tools: ToolsPane()
        case .tabs: TabsPane()
        case .home: HomePane()
        case .lockScreen: LockScreenPane()
        case .gestures: GesturesPane()
        case .nowPlaying: NowPlayingPane()
        case .weatherCalendar: WeatherCalendarPane()
        case .systemStats: SystemStatsPane()
        case .timer: TimerPane()
        case .shelf: ShelfPane()
        case .clipboard: ClipboardPane()
        case .quickSettings: QuickSettingsPane()
        case .about: AboutPane()
        }
    }
}

private struct SidebarRow: View {
    let pane: SettingsPane
    @Environment(PermissionCenter.self) private var permissions

    var body: some View {
        Label {
            HStack {
                Text(pane.title)
                Spacer()
                if pane == .general, missing > 0 {
                    Text("\(missing)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.red))
                }
            }
        } icon: {
            Image(systemName: pane.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(pane.color.gradient))
        }
    }

    private var missing: Int {
        PermissionCenter.Kind.allCases.filter { permissions.status($0) != .granted }.count
    }
}

private struct SidebarSearch: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search settings", text: $text)
                .textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}
