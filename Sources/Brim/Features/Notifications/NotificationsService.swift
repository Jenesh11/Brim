import AppKit
import Observation
import SQLite3

/// Recent notifications, read (read-only) from macOS's notification store. That store
/// is private to the system, so Brim needs Full Disk Access to see it; nothing is sent
/// anywhere or changed.
@MainActor
@Observable
final class NotificationsService {
    struct Item: Identifiable, Equatable {
        let id: Int64
        let bundleID: String
        let appName: String
        let title: String
        let subtitle: String
        let body: String
        let date: Date
    }

    enum Access { case unknown, granted, denied }

    private(set) var items: [Item] = []
    private(set) var access: Access = .unknown
    var newestFirst = true
    /// New notifications, for the closed notch.
    @ObservationIgnored var onNew: ((Item) -> Void)?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastID: Int64 = 0
    @ObservationIgnored private var lastModified: Date?
    @ObservationIgnored private var clearedBefore = Date(timeIntervalSince1970: Prefs.value("notificationsClearedBefore", 0.0))

    static var databaseURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let modern = home.appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
        return modern
    }

    var visible: [Item] {
        let shown = items.filter { $0.date > clearedBefore }
        return newestFirst ? shown : shown.reversed()
    }

    /// Polls the store's modification time every few seconds; queries only on change.
    func start() {
        refresh(announce: false)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func clearAll() {
        clearedBefore = Date()
        Prefs.set(clearedBefore.timeIntervalSince1970, "notificationsClearedBefore")
        items = items.filter { $0.date > clearedBefore }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func open(_ item: Item) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @ObservationIgnored private var deniedTicks = 0

    private func poll() {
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

    private func apply(_ result: [Item]?, announce: Bool) {
        guard let result else {
            access = .denied
            return
        }
        access = .granted
        let newest = result.map(\.id).max() ?? 0
        if announce, lastID > 0 {
            for item in result where item.id > lastID && item.bundleID != Bundle.main.bundleIdentifier {
                onNew?(item)
            }
        }
        lastID = max(lastID, newest)
        if result != items { items = result }
    }

    nonisolated private static func query(path: String) -> [Item]? {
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

        var result: [Item] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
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
            result.append(Item(
                id: id,
                bundleID: bundleID,
                appName: appName,
                title: title,
                subtitle: subtitle,
                body: body,
                date: Date(timeIntervalSinceReferenceDate: delivered)
            ))
        }
        return result
    }
}
