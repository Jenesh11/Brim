import AppKit
import SwiftUI

/// Updates for your apps, a list of what's installed, and a cleaner for caches.
struct AppsView: View {
    enum Page: Hashable { case updates, installed, cleaner }

    @Environment(AppsService.self) private var apps
    @Environment(AppSettings.self) private var settings
    @State private var page: Page = .updates

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                NotchChips(options: [(Page.updates, "Updates"), (.installed, "Installed"), (.cleaner, "Cleaner")], selection: $page)
                Spacer()
                switch page {
                case .updates:
                    if apps.isChecking {
                        ProgressView().controlSize(.small)
                    }
                    PillButton(title: "Check for Updates", symbol: "arrow.clockwise") { apps.checkForUpdates() }
                        .disabled(apps.isChecking)
                case .installed:
                    Text("\(apps.apps.count) apps").font(.notch(10.5)).foregroundStyle(Theme.tertiary)
                case .cleaner:
                    if apps.isMeasuring { ProgressView().controlSize(.small) }
                    Text("\(ByteCountFormatter.string(fromByteCount: apps.reclaimable, countStyle: .file)) found")
                        .font(.notch(10.5, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            ZStack {
                switch page {
                case .updates: UpdatesList().transition(.opacity)
                case .installed: InstalledList().transition(.opacity)
                case .cleaner: CleanerList().transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity)
            .animation(Motion.animation(.content, settings), value: page)
        }
        .onAppear {
            if apps.lastChecked == nil { apps.checkForUpdates() }
        }
        .onChange(of: page) { _, page in
            if page == .cleaner { apps.measure() }
            if page == .installed, apps.apps.isEmpty { Task { await apps.scanApps() } }
        }
    }
}

private struct UpdatesList: View {
    @Environment(AppsService.self) private var apps

    var body: some View {
        if apps.updates.isEmpty {
            NotchEmptyState(
                symbol: apps.isChecking ? "arrow.triangle.2.circlepath" : "checkmark.seal.fill",
                title: apps.isChecking ? "Checking your apps…" : "Everything's up to date",
                message: apps.lastChecked.map { "Checked \($0.formatted(date: .omitted, time: .shortened)) · Apps that update themselves with Sparkle are checked; App Store apps update in the App Store." }
            )
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(apps.updates) { update in
                        UpdateRow(update: update)
                    }
                }
            }
        }
    }
}

private struct UpdateRow: View {
    let update: AppsService.Update
    @Environment(AppsService.self) private var apps
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: update.app.path)).resizable().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(update.app.name).font(.notch(12.5, weight: .semibold)).foregroundStyle(.white)
                HStack(spacing: 4) {
                    Text(update.app.version)
                    Image(systemName: "arrow.right").font(.system(size: 8, weight: .bold))
                    Text(update.latest).foregroundStyle(Theme.green)
                }
                .font(.notch(10.5, weight: .medium))
                .foregroundStyle(Theme.tertiary)
            }
            Spacer()
            if let notes = update.notes {
                Button("What's New") { NSWorkspace.shared.open(notes) }
                    .buttonStyle(PressableStyle(pressedScale: 0.94))
                    .font(.notch(10.5, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
            }
            if update.download != nil {
                Button("Direct Download") { apps.download(update) }
                    .buttonStyle(PressableStyle(pressedScale: 0.94))
                    .font(.notch(10.5, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
            }
            PillButton(title: "Open to Update", tint: Theme.accent) { apps.openToUpdate(update) }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
        .trackingHover($hovering)
    }
}

private struct InstalledList: View {
    @Environment(AppsService.self) private var apps
    @State private var query = ""

    var body: some View {
        VStack(spacing: 6) {
            NotchField(symbol: "magnifyingglass", placeholder: "Filter apps", text: $query, font: .notch(12), height: 28, autofocus: false)
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 4) {
                    ForEach(filtered) { app in
                        InstalledRow(app: app)
                    }
                }
            }
        }
    }

    private var filtered: [AppsService.InstalledApp] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return apps.apps }
        return apps.apps.filter { $0.name.lowercased().contains(needle) || $0.bundleID.lowercased().contains(needle) }
    }
}

private struct InstalledRow: View {
    let app: AppsService.InstalledApp
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.name).font(.notch(11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text([app.version, app.isAppStore ? "App Store" : (app.feed != nil ? "Self-updating" : nil)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.notch(9.5))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
        .contentShape(Rectangle())
        .trackingHover($hovering)
        .onTapGesture(count: 2) { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration()) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration()) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
            Button("Copy Bundle ID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(app.bundleID, forType: .string)
            }
        }
        .help(app.path)
    }
}

private struct CleanerList: View {
    @Environment(AppsService.self) private var apps
    @Environment(ActivityCenter.self) private var activities
    @Environment(NotchModel.self) private var model
    @State private var confirming: AppsService.CleanTarget?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                ForEach(apps.targets) { target in
                    HStack(spacing: 10) {
                        Image(systemName: target.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.accent.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(target.title).font(.notch(12, weight: .semibold)).foregroundStyle(.white)
                            Text(target.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? (apps.isMeasuring ? "Measuring…" : "Needs Full Disk Access"))
                                .font(.notch(10.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                        Spacer()
                        if apps.cleaningID == target.id {
                            ProgressView().controlSize(.small)
                        } else {
                            Button(target.isEmptyingTrash ? "Empty" : "Clean") { confirm(target) }
                                .buttonStyle(PressableStyle(pressedScale: 0.92))
                                .font(.notch(10.5, weight: .bold))
                                .foregroundStyle((target.size ?? 0) > 0 ? Theme.accent : Theme.tertiary)
                                .disabled((target.size ?? 0) == 0)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                    .help(target.detail)
                }
            }
        }
    }

    private func confirm(_ target: AppsService.CleanTarget) {
        let alert = NSAlert()
        alert.messageText = target.isEmptyingTrash ? "Empty the Trash?" : "Clean \(target.title)?"
        alert.informativeText = target.isEmptyingTrash
            ? "Everything in the Trash is deleted permanently. This can't be undone."
            : "\(target.detail). Its contents move to the Trash, so you can put anything back until you empty it."
        alert.addButton(withTitle: target.isEmptyingTrash ? "Empty Trash" : "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = target.isEmptyingTrash ? .critical : .warning
        model.isShowingMenu = true
        NSApp.activate()
        let response = alert.runModal()
        model.isShowingMenu = false
        guard response == .alertFirstButtonReturn else { return }
        Task {
            let ok = await apps.clean(target)
            activities.show(.status(symbol: ok ? "sparkles" : "exclamationmark.triangle.fill", text: ok ? "Cleaned" : "No access", tint: ok ? .green : .orange), duration: 2)
        }
    }
}
