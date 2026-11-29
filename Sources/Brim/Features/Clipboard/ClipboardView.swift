import BrimCore
import SwiftUI

/// A horizontal strip of recent copies. Click to copy again; pin the ones you reuse.
struct ClipboardView: View {
    @Environment(ClipboardService.self) private var clipboard
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var clipboard = clipboard
        let entries = clipboard.visibleEntries

        VStack(spacing: 10) {
            HStack(spacing: 6) {
                FilterChips(selection: $clipboard.filter)
                Spacer(minLength: 6)
                SearchField(text: $clipboard.query)
                    .frame(width: 150)
                IconButton(symbol: "trash", size: 11, help: "Clear history (keeps pinned)") {
                    withAnimation(Motion.animation(.content, settings)) { clipboard.clearUnpinned() }
                }
            }

            if entries.isEmpty {
                EmptyClipboard(capturing: settings.clipboardEnabled, searching: !clipboard.query.isEmpty || clipboard.filter != .all)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(entries) { entry in
                            ClipCard(entry: entry, justCopied: clipboard.lastCopiedID == entry.id)
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 2)
                    .animation(Motion.animation(.content, settings), value: entries.map(\.id))
                }
                .scrollClipDisabled()
            }
        }
    }
}

private struct FilterChips: View {
    @Binding var selection: ClipboardFilter
    @Namespace private var namespace

    private let filters: [(ClipboardFilter, String)] = [
        (.all, "All"), (.pinned, "Pinned"), (.text, "Text"), (.links, "Links"), (.images, "Images"), (.files, "Files"),
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(filters, id: \.0) { filter, title in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = filter }
                } label: {
                    Text(title)
                        .font(.notch(11, weight: .semibold))
                        .foregroundStyle(selection == filter ? .white : Theme.tertiary)
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background {
                            if selection == filter {
                                Capsule().fill(Color.white.opacity(0.15)).matchedGeometryEffect(id: "filter", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle(pressedScale: 0.92))
            }
        }
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.tertiary)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .font(.notch(11.5))
                .foregroundStyle(.white)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 10)).foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(Capsule().fill(Theme.card))
    }
}

private struct ClipCard: View {
    let entry: ClipboardEntry
    let justCopied: Bool
    @Environment(ClipboardService.self) private var clipboard
    @Environment(ActivityCenter.self) private var activities
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                SourceIcon(bundleID: entry.sourceBundleID, kind: entry.kind)
                Text(entry.sourceAppName ?? kindTitle)
                    .font(.notch(10, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if hovering || entry.isPinned {
                    Button { clipboard.togglePin(entry) } label: {
                        Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(entry.isPinned ? Theme.accent : Theme.secondary)
                    }
                    .buttonStyle(PressableStyle())
                    .help(entry.isPinned ? "Unpin" : "Pin")
                    .transition(.scale.combined(with: .opacity))
                }
                if hovering {
                    Button { withAnimation(Motion.animation(.content, settings)) { clipboard.remove(entry) } } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(PressableStyle())
                    .help("Delete")
                    .transition(.scale.combined(with: .opacity))
                } else {
                    Text(BrimFormat.age(of: entry.createdAt))
                        .font(.notch(10))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(10)
        .frame(width: 156, height: 114)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
        .overlay {
            if justCopied {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.6))
                    .overlay(Label("Copied", systemImage: "checkmark.circle.fill").font(.notch(13, weight: .bold)).foregroundStyle(Theme.green))
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .scaleEffect(hovering ? 1.025 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .trackingHover($hovering)
        .onTapGesture {
            withAnimation(Motion.animation(.micro, settings)) { clipboard.copy(entry) }
            Haptics.tap(settings)
        }
        .animation(Motion.animation(.micro, settings), value: justCopied)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help("Click to copy")
    }

    private var kindTitle: String {
        switch entry.kind {
        case .text: "Text"
        case .link: "Link"
        case .color: "Color"
        case .image: "Image"
        case .file: "File"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.kind {
        case .text:
            Text(entry.previewText)
                .font(.notch(11.5))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(4)
        case .link:
            let url = URL(string: entry.text ?? "")
            VStack(alignment: .leading, spacing: 3) {
                Text(url?.host ?? entry.previewText)
                    .font(.notch(12.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                Text(url?.path.isEmpty == false ? url!.path : entry.previewText)
                    .font(.notch(10.5))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(2)
            }
        case .color:
            let components = ClipboardClassifier.hexColor(entry.previewText)
            HStack(spacing: 10) {
                Circle()
                    .fill(components.map { Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue, opacity: $0.alpha) } ?? .gray)
                    .frame(width: 36, height: 36)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.2)))
                Text(entry.previewText.uppercased())
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            .frame(maxHeight: .infinity)
        case .image:
            if let url = clipboard.imageURL(for: entry), let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        case .file:
            HStack(spacing: 8) {
                if let path = entry.filePaths?.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 34, height: 34)
                }
                Text(entry.previewText)
                    .font(.notch(11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(3)
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct SourceIcon: View {
    let bundleID: String?
    let kind: ClipboardEntry.Kind

    var body: some View {
        if let bundleID, let icon = NSWorkspace.shared.appIcon(for: bundleID) {
            Image(nsImage: icon).resizable().frame(width: 14, height: 14)
        } else {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.tertiary).frame(width: 14, height: 14)
        }
    }

    private var symbol: String {
        switch kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .color: "paintpalette.fill"
        case .image: "photo"
        case .file: "doc"
        }
    }
}

private struct EmptyClipboard: View {
    let capturing: Bool
    let searching: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: capturing ? "doc.on.clipboard" : "pause.circle")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
            Text(searching ? "No matches" : (capturing ? "Nothing copied yet" : "Clipboard history is paused"))
                .font(.notch(13, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            Text(searching ? "Try another filter or search." : "Copies stay on this Mac. Password managers are ignored.")
                .font(.notch(11))
                .foregroundStyle(Theme.tertiary)
        }
    }
}
