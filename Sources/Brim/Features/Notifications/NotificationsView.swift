import AppKit
import BrimCore
import SwiftUI

struct NotificationsView: View {
    @Environment(NotificationsService.self) private var notifications
    @Environment(PermissionCenter.self) private var permissions
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Group {
            if !notifications.isWatchingBanners, notifications.access != .granted, notifications.items.isEmpty {
                NotchEmptyState(
                    symbol: "bell.badge",
                    title: "Notifications from every app",
                    message: "Allow Accessibility and Brim shows WhatsApp, Discord, Messages and every other app's notifications on the notch as they arrive. They never leave this Mac."
                ) {
                    HStack(spacing: 8) {
                        PillButton(title: "Allow Accessibility", symbol: "accessibility", tint: Theme.accent) { permissions.request(.accessibility) }
                        PillButton(title: "Add History", symbol: "lock.doc.fill") { permissions.request(.fullDiskAccess) }
                    }
                }
            } else {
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
            if !notifications.isWatchingBanners {
                PermissionHint(text: "Allow Accessibility to see new notifications the moment they arrive.", action: "Allow") {
                    permissions.request(.accessibility)
                }
            } else if notifications.access == .denied, settings.notificationHistoryHint {
                PermissionHint(text: "Full Disk Access adds notifications from before Brim started.", action: "Add") {
                    permissions.request(.fullDiskAccess)
                } dismiss: {
                    settings.notificationHistoryHint = false
                }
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
                AppIcon(bundleID: item.bundleID, appName: item.appName).frame(width: 28, height: 28)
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

/// A one-line nudge to allow something, with a button and an optional close.
private struct PermissionHint: View {
    let text: String
    let action: String
    let perform: () -> Void
    var dismiss: (() -> Void)?

    init(text: String, action: String, perform: @escaping () -> Void, dismiss: (() -> Void)? = nil) {
        self.text = text
        self.action = action
        self.perform = perform
        self.dismiss = dismiss
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
            Text(text).font(.notch(11)).foregroundStyle(Theme.secondary).lineLimit(2)
            Spacer(minLength: 4)
            PillButton(title: action, tint: Theme.accent.opacity(0.9), action: perform)
            if let dismiss {
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }
}

/// An app's icon by bundle identifier (or, failing that, by the name of a running app),
/// with a bell when it can't be found.
struct AppIcon: View {
    let bundleID: String
    var appName: String = ""

    var body: some View {
        if let icon = NSWorkspace.shared.appIcon(for: bundleID)
            ?? NSWorkspace.shared.runningApplications.first(where: { !appName.isEmpty && $0.localizedName == appName })?.icon {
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
