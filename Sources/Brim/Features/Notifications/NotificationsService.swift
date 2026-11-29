import AppKit
import ApplicationServices
import Observation
import SQLite3

/// Notifications from every app, from two sources:
///
/// - **Live banners** (needs Accessibility): each banner macOS shows is mirrored on the
///   notch the moment it appears. This is what makes WhatsApp, Discord and the rest
///   show up, and it respects Focus — banners macOS holds back, Brim holds back too.
/// - **macOS's notification store** (needs Full Disk Access): adds history from before
///   Brim started and exact app identities. Read-only; nothing leaves the Mac.
@MainActor
@Observable
final class NotificationsService {
    struct Item: Identifiable, Equatable, Codable {
        let id: String
        let bundleID: String
        let appName: String
        let title: String
        let subtitle: String
        let body: String
        let date: Date
    }

    enum Access { case unknown, granted, denied }

    private(set) var items: [Item] = []
    /// Full Disk Access, for the notification store.
    private(set) var access: Access = .unknown
    /// Accessibility, for live banners.
    private(set) var isWatchingBanners = false
    var newestFirst = true
    /// New notifications, for the closed notch.
    @ObservationIgnored var onNew: ((Item) -> Void)?

    @ObservationIgnored private let watcher = NotificationBannerWatcher()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastRecordID: Int64 = 0
    @ObservationIgnored private var lastModified: Date?
    @ObservationIgnored private var storeItems: [Item] = []
    @ObservationIgnored private var liveItems: [Item] = Prefs.decoded("notifications.live") ?? []
    @ObservationIgnored private var banners: [String: AXUIElement] = [:]
    @ObservationIgnored private var clearedBefore = Date(timeIntervalSince1970: Prefs.value("notificationsClearedBefore", 0.0))
    @ObservationIgnored private var deniedTicks = 0
    @ObservationIgnored private var running = false

    static var databaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
    }

    var visible: [Item] {
        let shown = items.filter { $0.date > clearedBefore }
        return newestFirst ? shown : shown.reversed()
    }

    func start() {
        guard !running else { return }
        running = true
        watcher.onBanner = { [weak self] banner in self?.receive(banner) }
        watcher.start()
        isWatchingBanners = watcher.isAttached
        merge()
        refresh(announce: false)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        running = false
        watcher.stop()
        isWatchingBanners = false
        timer?.invalidate()
        timer = nil
    }

    func clearAll() {
        clearedBefore = Date()
        Prefs.set(clearedBefore.timeIntervalSince1970, "notificationsClearedBefore")
        liveItems.removeAll()
        Prefs.encode(liveItems, "notifications.live")
        merge()
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens the conversation through macOS's banner while it's still up, else the app.
    func open(id: String, bundleID: String, appName: String) {
        if let banner = banners[id], NotificationBannerWatcher.press(banner) { return }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL
            ?? NSWorkspace.shared.runningApplications.first { $0.localizedName == appName }?.bundleURL
        if let url {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func open(_ item: Item) {
        open(id: item.id, bundleID: item.bundleID, appName: item.appName)
    }

    // MARK: Live banners

    private func receive(_ banner: NotificationBannerWatcher.Banner) {
        isWatchingBanners = true
        guard banner.bundleID != Bundle.main.bundleIdentifier else { return }
        let item = Item(
            id: "live-" + banner.id,
            bundleID: banner.bundleID ?? "",
            appName: banner.appName,
            title: banner.title,
            subtitle: banner.subtitle,
            body: banner.body,
            date: Date()
        )
        liveItems.insert(item, at: 0)
        liveItems = Array(liveItems.prefix(60))
        banners[item.id] = banner.element
        if banners.count > 40 {
            let recent = Set(liveItems.prefix(30).map(\.id))
            banners = banners.filter { recent.contains($0.key) }
        }
        Prefs.encode(liveItems, "notifications.live")
        merge()
        onNew?(item)
    }

    // MARK: Notification store

    private func poll() {
        isWatchingBanners = watcher.isAttached
        if access == .denied {
            // Without access, try again only now and then.
            deniedTicks += 1
            guard deniedTicks % 10 == 0 else { return }
        }
        let wal = URL(fileURLWithPath: Self.databaseURL.path + "-wal")
        let values = (try? wal.resourceValues(forKeys: [.contentModificationDateKey])) ?? (try? Self.databaseURL.resourceValues(forKeys: [.contentModificationDateKey]))
        let modified = values?.contentModificationDate
        guard modified != lastModified || access != .granted else { return }
        lastModified = modified
        refresh(announce: true)
    }

    func refresh(announce: Bool) {
        let path = Self.databaseURL.path
        Task.detached(priority: .utility) {
            let result = Self.query(path: path)
            await MainActor.run { self.apply(result, announce: announce) }
        }
    }

    private func apply(_ result: [(record: Int64, item: Item)]?, announce: Bool) {
        guard let result else {
            access = .denied
            return
        }
        access = .granted
        let newest = result.map(\.record).max() ?? 0
        // Live banners announce first; the store speaks up only when Brim can't watch
        // banners (no Accessibility), so nothing shows twice.
        if announce, lastRecordID > 0, !watcher.isAttached {
            for entry in result where entry.record > lastRecordID && entry.item.bundleID != Bundle.main.bundleIdentifier {
                onNew?(entry.item)
            }
        }
        lastRecordID = max(lastRecordID, newest)
        storeItems = result.map(\.item)
        merge()
    }

    /// The store's list, plus live banners it doesn't have (yet, or at all).
    private func merge() {
        let unmatched = liveItems.filter { live in
            !storeItems.contains { stored in
                stored.title == live.title && stored.body == live.body && abs(stored.date.timeIntervalSince(live.date)) < 120
            }
        }
        let merged = (storeItems + unmatched).sorted { $0.date > $1.date }
        if merged != items { items = merged }
    }

    nonisolated private static func query(path: String) -> [(record: Int64, item: Item)]? {
        var database: OpaquePointer?
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let database else {
            sqlite3_close(database)
            return nil
        }
        defer { sqlite3_close(database) }
        let sql = """
        SELECT r.rec_id, a.identifier, r.data, r.delivered_date
        FROM record r JOIN app a ON r.app_id = a.app_id
        ORDER BY r.delivered_date DESC LIMIT 60
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }

        var result: [(record: Int64, item: Item)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let record = sqlite3_column_int64(statement, 0)
            let bundleID = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            let delivered = sqlite3_column_double(statement, 3)
            var title = "", subtitle = "", body = ""
            if let bytes = sqlite3_column_blob(statement, 2) {
                let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 2)))
                if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                   let request = plist["req"] as? [String: Any] {
                    title = request["titl"] as? String ?? ""
                    subtitle = request["subt"] as? String ?? ""
                    body = request["body"] as? String ?? ""
                }
            }
            guard !(title.isEmpty && body.isEmpty) else { continue }
            let appName = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
            result.append((record, Item(
                id: "db-\(record)",
                bundleID: bundleID,
                appName: appName,
                title: title,
                subtitle: subtitle,
                body: body,
                date: Date(timeIntervalSinceReferenceDate: delivered)
            )))
        }
        return result
    }
}
