import AppKit
import BrimCore
import SwiftUI

struct NotificationsView: View {
    @Environment(NotificationsService.self) private var notifications
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Group {
            switch notifications.access {
            case .denied:
                NotchEmptyState(
                    symbol: "bell.badge",
                    title: "See your recent notifications",
                    message: "macOS keeps notifications in a protected place. Give Brim Full Disk Access to read them — read-only, and they never leave this Mac."
                ) {
                    HStack(spacing: 8) {
                        PillButton(title: "Open Full Disk Access", symbol: "lock.open.fill", tint: Theme.accent) { notifications.openFullDiskAccessSettings() }
                        PillButton(title: "Check Again", symbol: "arrow.clockwise") { notifications.refresh(announce: false) }
                    }
                }
            default:
                content
            }
        }
    }

    private var content: some View {
        @Bindable var notifications = notifications
        let items = notifications.visible
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Notifications").font(.notch(13, weight: .bold)).foregroundStyle(.white)
                Spacer()
                Button {
                    withAnimation(Motion.animation(.content, settings)) { notifications.newestFirst.toggle() }
                } label: {
                    Label(notifications.newestFirst ? "Newest first" : "Oldest first", systemImage: "arrow.up.arrow.down")
                        .font(.notch(11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                }
                .buttonStyle(PressableStyle(pressedScale: 0.94))
                PillButton(title: "Clear All", tint: Theme.control) {
                    withAnimation(Motion.animation(.content, settings)) { notifications.clearAll() }
                }
                .disabled(items.isEmpty)
            }
            if items.isEmpty {
                NotchEmptyState(symbol: "bell.slash", title: "No notifications", message: "New ones appear here as they arrive.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(items) { item in
                            NotificationRow(item: item)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .animation(Motion.animation(.content, settings), value: items.map(\.id))
                }
            }
        }
    }
}

private struct NotificationRow: View {
    let item: NotificationsService.Item
    @Environment(NotificationsService.self) private var notifications
    @State private var hovering = false

    var body: some View {
        Button { notifications.open(item) } label: {
            HStack(alignment: .top, spacing: 10) {
                AppIcon(bundleID: item.bundleID).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(item.title.isEmpty ? item.appName : item.title)
                            .font(.notch(12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(BrimFormat.age(of: item.date))
                            .font(.notch(10.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle).font(.notch(11.5, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                    if !item.body.isEmpty {
                        Text(item.body).font(.notch(11.5)).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.98))
        .trackingHover($hovering)
        .help("Open \(item.appName)")
    }
}

/// An app's icon by bundle identifier, with a bell when the app isn't installed.
struct AppIcon: View {
    let bundleID: String

    var body: some View {
        if let icon = NSWorkspace.shared.appIcon(for: bundleID) {
            Image(nsImage: icon).resizable().interpolation(.high)
        } else {
            Image(systemName: "bell.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.red))
        }
    }
}
