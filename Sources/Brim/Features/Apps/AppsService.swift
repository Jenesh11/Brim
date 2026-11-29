import AppKit
import Observation

/// Installed apps, available updates and a cache cleaner.
///
/// Updates come from each app's own Sparkle feed (the `SUFeedURL` in its Info.plist),
/// the same feed the app checks itself; Mac App Store apps update through the App Store.
@MainActor
@Observable
final class AppsService {
    struct InstalledApp: Identifiable, Equatable, Sendable {
        var id: String { path }
        let path: String
        let name: String
        let bundleID: String
        let version: String
        let build: String
        let feed: URL?
        let isAppStore: Bool
        var size: Int64?
    }

    struct Update: Identifiable, Equatable, Sendable {
        var id: String { app.path }
        let app: InstalledApp
        let latest: String
        let download: URL?
        let notes: URL?
    }

    struct CleanTarget: Identifiable, Equatable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        let url: URL
        var size: Int64?
        var isEmptyingTrash = false
    }

    private(set) var apps: [InstalledApp] = []
    private(set) var updates: [Update] = []
    private(set) var isChecking = false
    private(set) var lastChecked: Date?
    private(set) var targets: [CleanTarget] = AppsService.defaultTargets
    private(set) var isMeasuring = false
    private(set) var cleaningID: String?

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static let defaultTargets: [CleanTarget] = [
        CleanTarget(id: "caches", title: "App Caches", detail: "Rebuilt by apps as needed", symbol: "internaldrive", url: home.appendingPathComponent("Library/Caches")),
        CleanTarget(id: "logs", title: "Logs", detail: "Diagnostic logs from apps", symbol: "doc.text", url: home.appendingPathComponent("Library/Logs")),
        CleanTarget(id: "derived", title: "Xcode Derived Data", detail: "Build products Xcode recreates", symbol: "hammer", url: home.appendingPathComponent("Library/Developer/Xcode/DerivedData")),
        CleanTarget(id: "simulator", title: "Simulator Caches", detail: "iOS Simulator caches", symbol: "iphone", url: home.appendingPathComponent("Library/Developer/CoreSimulator/Caches")),
        CleanTarget(id: "trash", title: "Trash", detail: "Empties the Trash for good", symbol: "trash", url: home.appendingPathComponent(".Trash"), isEmptyingTrash: true),
    ]

    // MARK: Apps

    func scanApps() async {
        let found = await Task.detached(priority: .utility) { Self.findApps() }.value
        apps = found
    }

    nonisolated private static func findApps() -> [InstalledApp] {
        let folders = ["/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        var result: [InstalledApp] = []
        var seen = Set<String>()
        for folder in folders {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { continue }
            for name in names {
                let path = (folder as NSString).appendingPathComponent(name)
                if name.hasSuffix(".app") {
                    if let app = read(path), seen.insert(app.bundleID).inserted { result.append(app) }
                } else if !name.hasPrefix("."), let inner = try? FileManager.default.contentsOfDirectory(atPath: path) {
                    // One level of folders, like /Applications/Microsoft Office.
                    for child in inner where child.hasSuffix(".app") {
                        if let app = read((path as NSString).appendingPathComponent(child)), seen.insert(app.bundleID).inserted { result.append(app) }
                    }
                }
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    nonisolated private static func read(_ path: String) -> InstalledApp? {
        guard let bundle = Bundle(path: path), let info = bundle.infoDictionary, let bundleID = bundle.bundleIdentifier else { return nil }
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? (path as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
        let feed = (info["SUFeedURL"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        let receipt = (path as NSString).appendingPathComponent("Contents/_MASReceipt/receipt")
        return InstalledApp(
            path: path,
            name: name,
            bundleID: bundleID,
            version: info["CFBundleShortVersionString"] as? String ?? "",
            build: info["CFBundleVersion"] as? String ?? "",
            feed: feed,
            isAppStore: FileManager.default.fileExists(atPath: receipt),
            size: nil
        )
    }

    // MARK: Updates

    func checkForUpdates() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            if apps.isEmpty { await scanApps() }
            let candidates = apps.filter { $0.feed != nil && !$0.isAppStore }
            var found: [Update] = []
            await withTaskGroup(of: Update?.self) { group in
                var iterator = candidates.makeIterator()
                // A few feeds at a time.
                for _ in 0..<6 {
                    guard let app = iterator.next() else { break }
                    group.addTask { await Self.check(app) }
                }
                while let result = await group.next() {
                    if let result { found.append(result) }
                    if let app = iterator.next() { group.addTask { await Self.check(app) } }
                }
            }
            updates = found.sorted { $0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending }
            lastChecked = Date()
            isChecking = false
        }
    }

    nonisolated private static func check(_ app: InstalledApp) async -> Update? {
        guard let feed = app.feed else { return nil }
        var request = URLRequest(url: feed, timeoutInterval: 12)
        request.setValue("Brim/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1") Sparkle", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        let items = AppcastParser.parse(data)
        let minimumOK = items.filter { item in
            guard let minimum = item.minimumSystemVersion else { return true }
            return ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(minimum))
        }
        guard let newest = minimumOK.max(by: { compare($0.build ?? $0.version ?? "", $1.build ?? $1.version ?? "") == .orderedAscending }) else { return nil }
        // Sparkle compares the bundle version (build); fall back to the marketing version.
        let installed = newest.build != nil ? app.build : app.version
        let latest = newest.build ?? newest.version ?? ""
        guard !latest.isEmpty, compare(latest, installed) == .orderedDescending else { return nil }
        return Update(app: app, latest: newest.version ?? latest, download: newest.enclosure, notes: newest.notes)
    }

    nonisolated private static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.compare(rhs, options: .numeric)
    }

    /// Opens the app so its own updater installs the new version.
    func openToUpdate(_ update: Update) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: update.app.path), configuration: NSWorkspace.OpenConfiguration())
    }

    func download(_ update: Update) {
        if let url = update.download { NSWorkspace.shared.open(url) }
    }

    // MARK: Cleaner

    func measure() {
        guard !isMeasuring else { return }
        isMeasuring = true
        let snapshot = targets
        Task {
            var measured = snapshot
            for index in measured.indices {
                let url = measured[index].url
                measured[index].size = await Task.detached(priority: .utility) { Self.size(of: url) }.value
            }
            targets = measured
            isMeasuring = false
        }
    }

    nonisolated private static func size(of url: URL) -> Int64? {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard FileManager.default.isReadableFile(atPath: url.path),
              let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        else { return nil }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    /// Moves a folder's contents to the Trash (or empties the Trash). Returns false if
    /// macOS refused access.
    func clean(_ target: CleanTarget) async -> Bool {
        cleaningID = target.id
        defer { cleaningID = nil }
        if target.isEmptyingTrash {
            let result = await Shell.appleScript("tell application \"Finder\" to empty trash", timeout: 120)
            measure()
            return result.ok
        }
        let url = target.url
        let ok: Bool = await Task.detached(priority: .userInitiated) {
            guard let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { return false }
            for item in items {
                // Skip anything an app currently holds open or protects; that's expected.
                try? FileManager.default.trashItem(at: item, resultingItemURL: nil)
            }
            return true
        }.value
        measure()
        return ok
    }

    var reclaimable: Int64 {
        targets.compactMap(\.size).reduce(0, +)
    }
}

private extension OperatingSystemVersion {
    init(_ string: String) {
        let parts = string.split(separator: ".").compactMap { Int($0) }
        self.init(majorVersion: parts.first ?? 0, minorVersion: parts.count > 1 ? parts[1] : 0, patchVersion: parts.count > 2 ? parts[2] : 0)
    }
}

/// Reads the newest items out of a Sparkle appcast.
final class AppcastParser: NSObject, XMLParserDelegate {
    struct Item {
        var version: String?
        var build: String?
        var enclosure: URL?
        var notes: URL?
        var minimumSystemVersion: String?
    }

    private var items: [Item] = []
    private var current: Item?
    private var text = ""

    static func parse(_ data: Data) -> [Item] {
        let delegate = AppcastParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        switch name {
        case "item":
            current = Item()
        case "enclosure":
            current?.enclosure = attributes["url"].flatMap(URL.init(string:))
            if let version = attributes["sparkle:shortVersionString"] { current?.version = version }
            if let build = attributes["sparkle:version"] { current?.build = build }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "sparkle:shortVersionString": if !value.isEmpty { current?.version = value }
        case "sparkle:version": if !value.isEmpty { current?.build = value }
        case "sparkle:minimumSystemVersion": if !value.isEmpty { current?.minimumSystemVersion = value }
        case "sparkle:releaseNotesLink": current?.notes = URL(string: value)
        case "item":
            if let current { items.append(current) }
            current = nil
        default: break
        }
    }
}
