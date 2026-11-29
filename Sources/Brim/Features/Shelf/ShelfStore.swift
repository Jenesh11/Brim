import AppKit
import Observation
import UniformTypeIdentifiers

/// Files parked on the notch. Items are stored as bookmarks so they follow files that
/// move, and the shelf survives relaunches. Text, links and images dropped from other
/// apps are saved as small files Brim owns.
@MainActor
@Observable
final class ShelfStore {
    struct Item: Identifiable, Codable, Hashable {
        let id: UUID
        var bookmark: Data
        var path: String
        var addedAt: Date
        /// Created by Brim from dropped content; deleted from disk when removed.
        var isOwnedCopy: Bool

        var url: URL { URL(fileURLWithPath: path) }
        var name: String { url.lastPathComponent }
    }

    private(set) var items: [Item] = []

    @ObservationIgnored private let indexURL = AppInfo.supportDirectory.appendingPathComponent("shelf.json")
    @ObservationIgnored private let dropsFolder: URL = {
        let url = AppInfo.supportDirectory.appendingPathComponent("Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let dropTypes: [UTType] = [.fileURL, .url, .image, .plainText]

    var isEmpty: Bool { items.isEmpty }

    init() {
        load()
    }

    // MARK: Adding

    func add(_ urls: [URL]) {
        var changed = false
        for url in urls where url.isFileURL {
            let standardized = url.standardizedFileURL
            guard !items.contains(where: { $0.path == standardized.path }),
                  let bookmark = try? standardized.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            else { continue }
            let owned = standardized.path.hasPrefix(dropsFolder.path)
            items.append(Item(id: UUID(), bookmark: bookmark, path: standardized.path, addedAt: Date(), isOwnedCopy: owned))
            changed = true
        }
        if changed { save() }
    }

    /// Accepts anything dragged onto the notch. Returns whether any of it was usable.
    @discardableResult
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.add([url]) } }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.saveWebLink(url) } }
                }
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                accepted = true
                _ = provider.loadObject(ofClass: NSImage.self) { [weak self] image, _ in
                    guard let image = image as? NSImage, let data = image.pngData(maxDimension: 4096) else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.saveOwned(data, name: "Image", ext: "png") } }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                accepted = true
                _ = provider.loadObject(ofClass: String.self) { [weak self] text, _ in
                    guard let text, !text.isEmpty else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.saveOwned(Data(text.utf8), name: Self.title(for: text), ext: "txt") } }
                }
            }
        }
        return accepted
    }

    // MARK: Removing

    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        if item.isOwnedCopy { try? FileManager.default.removeItem(at: item.url) }
        save()
    }

    func clear() {
        for item in items where item.isOwnedCopy {
            try? FileManager.default.removeItem(at: item.url)
        }
        items.removeAll()
        save()
    }

    // MARK: Acting

    /// Resolves the bookmark, following the file if it moved. Nil if it's gone.
    func resolvedURL(for item: Item) -> URL? {
        var stale = false
        if let url = try? URL(resolvingBookmarkData: item.bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) {
            if url.path != item.path, let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].path = url.path
                if stale, let fresh = try? url.bookmarkData() { items[index].bookmark = fresh }
                save()
            }
            return url
        }
        return FileManager.default.fileExists(atPath: item.path) ? item.url : nil
    }

    func open(_ item: Item) {
        guard let url = resolvedURL(for: item) else { return }
        NSWorkspace.shared.open(url)
    }

    func reveal(_ items: [Item]) {
        let urls = items.compactMap(resolvedURL(for:))
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyPaths(_ items: [Item]) {
        let paths = items.compactMap { resolvedURL(for: $0)?.path }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    func share(_ items: [Item], via service: NSSharingService.Name = .sendViaAirDrop) {
        let urls = items.compactMap(resolvedURL(for:))
        guard !urls.isEmpty, let sharing = NSSharingService(named: service) else { return }
        NSApp.activate()
        sharing.perform(withItems: urls)
    }

    func itemProvider(for item: Item) -> NSItemProvider {
        guard let url = resolvedURL(for: item) else { return NSItemProvider() }
        return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
    }

    // MARK: Persistence

    private func saveOwned(_ data: Data, name: String, ext: String) {
        let url = uniqueURL(name: name, ext: ext)
        do {
            try data.write(to: url, options: .atomic)
            add([url])
        } catch {
            Log.app.error("Shelf couldn't save dropped content: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveWebLink(_ url: URL) {
        if url.isFileURL {
            add([url])
            return
        }
        let plist: [String: Any] = ["URL": url.absoluteString]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else { return }
        saveOwned(data, name: url.host ?? "Link", ext: "webloc")
    }

    private func uniqueURL(name: String, ext: String) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-").prefix(60)
        var candidate = dropsFolder.appendingPathComponent("\(safe).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dropsFolder.appendingPathComponent("\(safe) \(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    private nonisolated static func title(for text: String) -> String {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Text"
        let trimmed = firstLine.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Text" : String(trimmed.prefix(40))
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([Item].self, from: data)
        else { return }
        items = saved.filter { FileManager.default.fileExists(atPath: $0.path) || !$0.bookmark.isEmpty }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}
