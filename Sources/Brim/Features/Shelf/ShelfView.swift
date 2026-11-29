import QuickLookThumbnailing
import SwiftUI

/// Files parked on the notch. Drop anything on it; drag items out to use them.
struct ShelfView: View {
    @Environment(ShelfStore.self) private var shelf
    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ZStack {
            if shelf.isEmpty {
                DropZone(isTargeted: model.isDropTargeted)
                    .transition(.opacity)
            } else {
                HStack(spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            ForEach(shelf.items) { item in
                                ShelfTile(item: item)
                                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                            }
                        }
                        .padding(.vertical, 4)
                        .animation(Motion.animation(.content, settings), value: shelf.items)
                    }
                    .scrollClipDisabled()

                    VStack(spacing: 6) {
                        IconButton(symbol: "airplayaudio", size: 12, help: "AirDrop everything") {
                            shelf.share(shelf.items)
                        }
                        IconButton(symbol: "folder", size: 12, help: "Show everything in Finder") {
                            shelf.reveal(shelf.items)
                        }
                        IconButton(symbol: "trash", size: 12, help: "Clear the shelf") {
                            withAnimation(Motion.animation(.content, settings)) { shelf.clear() }
                        }
                    }
                }
                .overlay {
                    if model.isDropTargeted {
                        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                            .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                            .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.accent.opacity(0.08)))
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
            }
        }
        .animation(Motion.animation(.content, settings), value: model.isDropTargeted)
        .animation(Motion.animation(.content, settings), value: shelf.isEmpty)
    }
}

private struct DropZone: View {
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: isTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(isTargeted ? Theme.accent : Theme.tertiary)
                .symbolEffect(.bounce, value: isTargeted)
                .contentTransition(.symbolEffect(.replace))
            Text(isTargeted ? "Drop to keep it here" : "Drop files here")
                .font(.notch(14, weight: .semibold))
                .foregroundStyle(isTargeted ? .white : Theme.secondary)
            Text("Drag files, images or text onto the notch, then drag them out wherever you need them.")
                .font(.notch(11.5))
                .foregroundStyle(Theme.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(isTargeted ? Theme.accent : Theme.quaternary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(isTargeted ? Theme.accent.opacity(0.08) : .clear))
        }
        .scaleEffect(isTargeted ? 1.015 : 1)
    }
}

private struct ShelfTile: View {
    let item: ShelfStore.Item
    @Environment(ShelfStore.self) private var shelf
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            FileThumbnail(url: item.url, size: 58)
            Text(item.name)
                .font(.notch(10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 80, height: 28, alignment: .top)
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button {
                    withAnimation(Motion.animation(.content, settings)) { shelf.remove(item) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color(white: 0.3)))
                }
                .buttonStyle(PressableStyle())
                .offset(x: 4, y: -4)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .scaleEffect(hovering ? 1.03 : 1)
        .trackingHover($hovering)
        .onTapGesture(count: 2) { shelf.open(item) }
        .onDrag {
            let provider = shelf.itemProvider(for: item)
            if settings.shelfRemoveAfterDragOut {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { shelf.remove(item) }
            }
            return provider
        }
        .contextMenu {
            Button("Open") { shelf.open(item) }
            Button("Show in Finder") { shelf.reveal([item]) }
            Button("Copy Path") { shelf.copyPaths([item]) }
            Button("AirDrop…") { shelf.share([item]) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(item) }
        }
        .help(item.path)
    }
}

/// A Quick Look thumbnail, falling back to the Finder icon.
struct FileThumbnail: View {
    let url: URL
    let size: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: size, height: size),
                scale: NSScreen.main?.backingScaleFactor ?? 2,
                representationTypes: .thumbnail
            )
            if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                thumbnail = representation.nsImage
            }
        }
    }
}
