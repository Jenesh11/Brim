import AppKit
import SwiftUI

/// An `NSMenuItem` that runs a closure.
final class MenuAction: NSMenuItem {
    private let handler: () -> Void

    init(
        _ title: String,
        symbol: String? = nil,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = [.command],
        enabled: Bool = true,
        checked: Bool = false,
        handler: @escaping () -> Void
    ) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
        keyEquivalentModifierMask = modifiers
        isEnabled = enabled
        state = checked ? .on : .off
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func run() { handler() }
}

extension NSMenu {
    static func notch(_ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.appearance = NSAppearance(named: .darkAqua)
        items.forEach(menu.addItem)
        return menu
    }
}

/// Holds the AppKit view a menu pops up from.
final class MenuAnchor {
    weak var view: NSView?
}

private struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }
}

/// A button that pops up a native menu just below itself. The notch stays open while
/// the menu is up, even when the menu reaches past the notch.
struct NotchMenuButton<Label: View>: View {
    let makeMenu: () -> NSMenu
    @ViewBuilder var label: Label

    @Environment(NotchModel.self) private var model
    @State private var anchor = MenuAnchor()

    var body: some View {
        Button(action: show) { label }
            .buttonStyle(PressableStyle())
            .background(MenuAnchorView(anchor: anchor))
    }

    private func show() {
        guard let view = anchor.view else { return }
        model.isShowingMenu = true
        let menu = makeMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 6 : -6), in: view)
        model.isShowingMenu = false
    }
}

// MARK: - Menus

@MainActor
enum NotchMenus {
    /// The ⋯ menu: quick tools that act right away.
    static func actions(_ env: AppEnvironment) -> NSMenu {
        let timer = env.timer
        let stopwatchActive = timer.isActive && timer.mode == .stopwatch
        let pomodoroActive = timer.isActive && timer.mode == .pomodoro
        let recording = env.capture.isRecording

        return .notch([
            MenuAction(env.songID.isListening ? "Stop Listening" : "Identify Song", symbol: "shazam.logo") { env.songID.toggle() },
            .separator(),
            MenuAction(stopwatchActive ? (timer.isRunning ? "Pause Stopwatch" : "Resume Stopwatch") : "Start Stopwatch", symbol: "stopwatch") {
                stopwatchActive ? timer.togglePause() : timer.startStopwatch()
            },
            MenuAction("Reset Stopwatch", symbol: "arrow.counterclockwise", enabled: stopwatchActive) { timer.stop() },
            MenuAction(pomodoroActive ? "Stop Pomodoro" : "Start Pomodoro", symbol: "brain.head.profile") {
                pomodoroActive ? timer.stop() : timer.startPomodoro()
            },
            .separator(),
            MenuAction("Capture Screenshot", symbol: "camera.viewfinder") { env.runTool { env.capture.captureScreenshot() } },
            MenuAction("Capture Element", symbol: "macwindow") { env.runTool { env.capture.captureElement() } },
            MenuAction("Capture Text", symbol: "text.viewfinder") { env.runTool { env.capture.captureText() } },
            MenuAction(recording ? "Stop Recording" : "Record Whole Screen", symbol: recording ? "stop.circle.fill" : "record.circle") {
                recording ? env.capture.stopRecording() : env.runTool { env.capture.recordWholeScreen() }
            },
            MenuAction("Record Area", symbol: "rectangle.dashed.badge.record", enabled: !recording) { env.runTool { env.capture.recordArea() } },
            .separator(),
            MenuAction("Pick a Color", symbol: "eyedropper") { env.pickColor() },
            MenuAction(env.privacy.isArmed ? "Turn Off Camera Guard" : "Turn On Camera Guard", symbol: "video.badge.checkmark") {
                env.toggleCameraGuard()
            },
            MenuAction("Clean Keyboard", symbol: "keyboard") { env.cleanKeyboard() },
            MenuAction("Clean Screen", symbol: "sparkles.rectangle.stack") { env.runTool { env.cleanScreen() } },
            .separator(),
            MenuAction("Brim Settings…", symbol: "gearshape", key: ",") {
                env.notch.close()
                env.showSettings()
            },
            MenuAction("Quit Brim", symbol: "power", key: "q") { env.quit() },
        ])
    }

    /// Every tab, with ⌘ shortcuts for the ones in the bar.
    static func tabs(_ env: AppEnvironment) -> NSMenu {
        let settings = env.settings
        let model = env.notch
        var items: [NSMenuItem] = [NSMenuItem.sectionHeader(title: "Tabs")]
        for (index, tab) in settings.visibleTabs.enumerated() {
            items.append(MenuAction(
                tab.title,
                symbol: tab.symbol,
                key: index < 9 ? "\(index + 1)" : "",
                checked: model.selectedTab == tab
            ) { model.select(tab) })
        }
        let hidden = settings.tabOrder.filter { settings.hiddenTabs.contains($0) }
        if !hidden.isEmpty {
            items.append(.separator())
            items.append(NSMenuItem.sectionHeader(title: "More"))
            for tab in hidden {
                items.append(MenuAction(tab.title, symbol: tab.symbol, checked: model.selectedTab == tab) { model.select(tab) })
            }
        }
        items.append(.separator())
        items.append(MenuAction("Edit Tabs…", symbol: "slider.horizontal.3") {
            model.close()
            env.showSettings(.tabs)
        })
        return .notch(items)
    }

    /// Where sound plays.
    static func outputs(_ env: AppEnvironment) -> NSMenu {
        env.audio.refreshOutputDevices()
        var items: [NSMenuItem] = [NSMenuItem.sectionHeader(title: "Play Sound Through")]
        for device in env.audio.outputDevices {
            items.append(MenuAction(device.name, symbol: device.symbol, checked: device.isDefault) {
                env.audio.selectOutput(device)
            })
        }
        items.append(.separator())
        items.append(MenuAction("Sound Settings…", symbol: "speaker.wave.2") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        })
        return .notch(items)
    }

    /// More for the current track.
    static func track(_ env: AppEnvironment) -> NSMenu {
        let nowPlaying = env.nowPlaying
        var items: [NSMenuItem] = []
        if let name = nowPlaying.sourceAppName {
            items.append(MenuAction("Open \(name)", symbol: "arrow.up.forward.app") { nowPlaying.openSourceApp() })
        }
        let query = [nowPlaying.title, nowPlaying.artist].filter { !$0.isEmpty }.joined(separator: " — ")
        items.append(MenuAction("Copy Song Title", symbol: "doc.on.doc", enabled: !query.isEmpty) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(query, forType: .string)
        })
        items.append(MenuAction("Search the Web", symbol: "magnifyingglass", enabled: !query.isEmpty) {
            var components = URLComponents(string: "https://duckduckgo.com/")!
            components.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = components.url { NSWorkspace.shared.open(url) }
        })
        items.append(.separator())
        items.append(MenuAction(env.settings.syncedLyrics ? "Hide Lyrics" : "Show Lyrics", symbol: "quote.bubble") {
            withAnimation(Motion.animation(.content, env.settings)) { env.settings.syncedLyrics.toggle() }
        })
        return .notch(items)
    }
}
