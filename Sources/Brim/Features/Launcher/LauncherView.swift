import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Pinned apps and folders, opened with one click.
@MainActor
@Observable
final class LauncherStore {
    struct Item: Identifiable, Codable, Equatable {
        var id: String { path }
        let path: String

        var url: URL { URL(fileURLWithPath: path) }
        var name: String { FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "") }
        var exists: Bool { FileManager.default.fileExists(atPath: path) }
        var isApp: Bool { path.hasSuffix(".app") }
    }

    private(set) var items: [Item] = JSONStore.load("launcher.json", as: [Item].self) ?? LauncherStore.defaults
    private(set) var running: Set<String> = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private static var defaults: [Item] {
        ["/System/Library/CoreServices/Finder.app", "/Applications/Safari.app", "/System/Applications/Mail.app", "/System/Applications/Notes.app", "/System/Applications/Calendar.app", "/System/Applications/System Settings.app"]
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map(Item.init(path:))
    }

    func start() {
        refreshRunning()
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshRunning() }
            })
        }
    }

    private func refreshRunning() {
        running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.standardizedFileURL.path })
    }

    /// Regular apps open right now that aren't pinned yet.
    var suggestions: [Item] {
        let pinned = Set(items.map(\.path))
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { $0.bundleURL?.standardizedFileURL.path }
            .filter { !pinned.contains($0) && !$0.contains("/Brim.app") }
            .prefix(6)
            .map(Item.init(path:))
    }

    func open(_ item: Item) {
        if item.isApp {
            NSWorkspace.shared.openApplication(at: item.url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    func add(_ urls: [URL]) {
        for url in urls {
            let item = Item(path: url.standardizedFileURL.path)
            if !items.contains(item) { items.append(item) }
        }
        save()
    }

    func remove(_ item: Item) {
        items.removeAll { $0 == item }
        save()
    }

    func move(_ item: Item, by delta: Int) {
        guard let index = items.firstIndex(of: item) else { return }
        let target = index + delta
        guard items.indices.contains(target) else { return }
        items.swapAt(index, target)
        save()
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.title = "Add to Launcher"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application, .folder]
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            MainActor.assumeIsolated { self?.add(panel.urls) }
        }
    }

    private func save() {
        JSONStore.save(items, "launcher.json")
    }
}

struct LauncherView: View {
    @Environment(LauncherStore.self) private var launcher
    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings

    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                    ForEach(launcher.items) { item in
                        LaunchTile(item: item, isRunning: launcher.running.contains(item.path)) {
                            launcher.open(item)
                            Haptics.tap(settings)
                            model.close()
                        }
                        .contextMenu {
                            Button("Open") { launcher.open(item) }
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                            Divider()
                            Button("Move Left") { withAnimation(Motion.animation(.content, settings)) { launcher.move(item, by: -1) } }
                            Button("Move Right") { withAnimation(Motion.animation(.content, settings)) { launcher.move(item, by: 1) } }
                            Divider()
                            Button("Remove from Launcher") { withAnimation(Motion.animation(.content, settings)) { launcher.remove(item) } }
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                    AddTile { launcher.choose() }
                }
                .animation(Motion.animation(.content, settings), value: launcher.items)
            }
            let suggestions = launcher.suggestions
            if !suggestions.isEmpty {
                HStack(spacing: 6) {
                    Text("Open now:")
                        .font(.notch(10.5, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                    ForEach(suggestions) { item in
                        Button {
                            withAnimation(Motion.animation(.content, settings)) { launcher.add([item.url]) }
                        } label: {
                            HStack(spacing: 3) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 15, height: 15)
                                Image(systemName: "plus").font(.system(size: 8, weight: .heavy)).foregroundStyle(Theme.tertiary)
                            }
                            .padding(.horizontal, 5)
                            .frame(height: 20)
                            .background(Capsule().fill(Theme.card))
                        }
                        .buttonStyle(PressableStyle())
                        .help("Add \(item.name)")
                    }
                }
            }
        }
        .onAppear { launcher.start() }
    }
}

private struct LaunchTile: View {
    let item: LauncherStore.Item
    let isRunning: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 46, height: 46)
                    .scaleEffect(hovering ? 1.08 : 1)
                    .shadow(color: .black.opacity(0.3), radius: hovering ? 6 : 2, y: 2)
                    .opacity(item.exists ? 1 : 0.35)
                Text(item.name)
                    .font(.notch(10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Circle()
                    .fill(Color.white.opacity(isRunning ? 0.7 : 0))
                    .frame(width: 3.5, height: 3.5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hovering ? Theme.cardHover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.9))
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.65), value: hovering)
        .help(item.path)
    }
}

private struct AddTile: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.quaternary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                Text("Add…")
                    .font(.notch(10.5, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                Color.clear.frame(width: 3.5, height: 3.5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hovering ? Theme.cardHover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.9))
        .onHover { hovering = $0 }
        .help("Add apps or folders")
    }
}
