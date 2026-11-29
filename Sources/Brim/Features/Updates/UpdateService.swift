import AppKit
import BrimCore
import CryptoKit
import Observation
import Security

/// Keeps Brim up to date from its GitHub releases, with nothing for you to do:
///
/// 1. A few seconds after launch, then every few hours, it asks GitHub for the latest
///    release and compares versions.
/// 2. A newer one downloads in the background (the zip attached to the release), and
///    must match the release's SHA-256 checksum, be Brim (same bundle identifier and
///    version) and carry a valid signature from the same signing identity as this copy.
/// 3. It's installed at a quiet moment — the notch closed and you away from the keyboard
///    for a little while — or when Brim quits. The old copy is swapped for the new one
///    and Brim reopens. Because both are signed alike, macOS keeps every permission.
@MainActor
@Observable
final class UpdateService {
    struct Release: Equatable {
        let version: String
        let notes: String
        let page: URL
        let archive: URL?
        let archiveName: String
        let checksums: URL?
    }

    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        /// Found, but not installing by itself (turned off, or Brim isn't in Applications).
        case available(Release, reason: String)
        case downloading(Release, progress: Double)
        case ready(Release)
        case installing(Release)
        case failed(String)
    }

    enum Event {
        case found(Release, installsItself: Bool)
        case installing(Release)
        case updated(version: String, notes: String)
    }

    private(set) var phase: Phase = .idle
    private(set) var lastChecked: Date? = {
        let seconds: Double = Prefs.value("updates.lastChecked", 0)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }()

    @ObservationIgnored var onEvent: ((Event) -> Void)?
    /// Whether now is a good time to swap Brim out from under you.
    @ObservationIgnored var isQuietMoment: (() -> Bool)?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var checkTimer: Timer?
    @ObservationIgnored private var installTimer: Timer?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var stagedApp: URL?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    private static let checkInterval: TimeInterval = 4 * 3600
    private static var stagingRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "dev.brim.Brim", isDirectory: true)
            .appendingPathComponent("Updates", isDirectory: true)
    }

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        announceIfJustUpdated()
        AppRelauncher.takeOver = { [weak self] in self?.install(relaunch: true, quitAfter: false) ?? false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in self?.checkIfDue() }
        checkTimer?.invalidate()
        checkTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self?.checkIfDue() }
            }
        }
    }

    func stop() {
        checkTimer?.invalidate()
        installTimer?.invalidate()
        task?.cancel()
        downloadTask?.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    /// Installs a downloaded update as Brim quits, without reopening.
    func installOnQuit() {
        install(relaunch: false, quitAfter: false)
    }

    var statusText: String {
        switch phase {
        case .idle, .upToDate:
            if let lastChecked {
                let when = Date().timeIntervalSince(lastChecked) < 60
                    ? "just now"
                    : RelativeDateTimeFormatter().localizedString(for: lastChecked, relativeTo: Date())
                return "You're up to date. Checked \(when)."
            }
            return "Brim checks for updates by itself."
        case .checking: return "Checking for updates…"
        case .available(let release, let reason): return "Brim \(release.version) is available. \(reason)"
        case .downloading(let release, let progress): return "Downloading Brim \(release.version)… \(Int(progress * 100))%"
        case .ready(let release):
            return settings.autoInstallUpdates
                ? "Brim \(release.version) is ready. It installs the next time you step away, or when Brim quits."
                : "Brim \(release.version) is ready to install."
        case .installing(let release): return "Installing Brim \(release.version)…"
        case .failed(let message): return message
        }
    }

    // MARK: Checking

    private func checkIfDue() {
        guard settings.checkForUpdates else { return }
        if let lastChecked, Date().timeIntervalSince(lastChecked) < Self.checkInterval, phase != .idle { return }
        check()
    }

    func check(userInitiated: Bool = false) {
        guard task == nil else { return }
        switch phase {
        case .downloading, .installing: return
        case .ready: if !userInitiated { return }
        default: break
        }
        guard let current = ReleaseVersion(AppInfo.version) else {
            phase = .failed("This build of Brim has no version number to compare.")
            return
        }
        guard let repository = Self.repository else { return }
        if case .ready = phase {} else { phase = .checking }
        task = Task { [weak self] in
            defer { self?.task = nil }
            do {
                let release = try await Self.fetchLatest(repository: repository)
                self?.found(release, current: current)
            } catch {
                self?.checkFailed(error, userInitiated: userInitiated)
            }
        }
    }

    private func found(_ release: Release?, current: ReleaseVersion) {
        markChecked()
        guard let release, let latest = ReleaseVersion(release.version), latest > current else {
            if case .ready = phase { return }
            phase = .upToDate
            return
        }
        if case .ready(let staged) = phase, staged.version == release.version { return }
        let blocker = installBlocker(for: release)
        let announced: String = Prefs.value("updates.announced", "")
        if announced != release.version {
            Prefs.set(release.version, "updates.announced")
            onEvent?(.found(release, installsItself: blocker == nil))
        }
        if let blocker {
            phase = .available(release, reason: blocker)
        } else {
            download(release)
        }
    }

    private func checkFailed(_ error: Error, userInitiated: Bool) {
        Log.app.error("Update check failed: \(error.localizedDescription, privacy: .public)")
        if case .ready = phase { return }
        phase = userInitiated ? .failed("Couldn't reach GitHub: \(error.localizedDescription)") : .idle
    }

    private func markChecked() {
        lastChecked = Date()
        Prefs.set(Date().timeIntervalSince1970, "updates.lastChecked")
    }

    /// Why this copy can't update itself, if it can't.
    private func installBlocker(for release: Release) -> String? {
        if release.archive == nil { return "Download it from GitHub." }
        if !settings.autoInstallUpdates { return "Install it from Settings › About." }
        let bundle = Bundle.main.bundleURL
        if bundle.path.contains("/AppTranslocation/") {
            return "Move Brim to Applications so it can update itself."
        }
        let parent = bundle.deletingLastPathComponent()
        guard parent.lastPathComponent == "Applications" else {
            return "Brim updates itself when it's in Applications."
        }
        let files = FileManager.default
        guard files.isWritableFile(atPath: parent.path), files.isWritableFile(atPath: bundle.path) else {
            return "Brim can't write to \(parent.path), so download it from GitHub."
        }
        return nil
    }

    // MARK: Downloading

    func download(_ release: Release) {
        guard let archive = release.archive else { return }
        phase = .downloading(release, progress: 0)
        downloadTask?.cancel()
        // The service lives as long as Brim, so holding it here is fine.
        downloadTask = Task { [self] in
            defer { downloadTask = nil }
            do {
                let folder = Self.stagingRoot.appendingPathComponent(release.version, isDirectory: true)
                try? FileManager.default.removeItem(at: Self.stagingRoot)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let zip = try await UpdateDownload.fetch(archive, to: folder.appendingPathComponent(release.archiveName)) { progress in
                    Task { @MainActor in self.downloadProgressed(progress, release: release) }
                }
                if let checksums = release.checksums {
                    let (data, _) = try await URLSession.shared.data(from: checksums)
                    guard let expected = Checksums.parse(String(decoding: data, as: UTF8.self))[release.archiveName] else {
                        throw UpdateError.message("The release has no checksum for \(release.archiveName).")
                    }
                    let actual = try await Task.detached(priority: .utility) { try Self.sha256(of: zip) }.value
                    guard actual == expected else { throw UpdateError.message("The download didn't match its checksum.") }
                }
                let app = try await Task.detached(priority: .utility) { try Self.expand(zip, into: folder) }.value
                try Self.verify(app, version: release.version)
                staged(app, release: release)
            } catch is CancellationError {
                return
            } catch {
                Log.app.error("Update download failed: \(error.localizedDescription, privacy: .public)")
                phase = .available(release, reason: "Brim couldn't install it by itself (\(error.localizedDescription)). Download it from GitHub.")
            }
        }
    }

    private func downloadProgressed(_ progress: Double, release: Release) {
        guard case .downloading(let current, _) = phase, current == release else { return }
        phase = .downloading(release, progress: progress)
    }

    private func staged(_ app: URL, release: Release) {
        stagedApp = app
        phase = .ready(release)
        Log.app.info("Brim \(release.version, privacy: .public) is ready to install")
        // Development aid: `Brim --install-update-when-ready` skips waiting for a quiet moment.
        if ProcessInfo.processInfo.arguments.contains("--install-update-when-ready") {
            install(relaunch: true, quitAfter: true)
            return
        }
        installTimer?.invalidate()
        installTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings.autoInstallUpdates, self.isQuietMoment?() == true else { return }
                self.install(relaunch: true, quitAfter: true)
            }
        }
    }

    // MARK: Installing

    /// Swaps in the downloaded copy once this one has quit, then reopens it if asked.
    /// Returns whether an install was set up.
    @discardableResult
    func install(relaunch: Bool = true, quitAfter: Bool = true) -> Bool {
        guard case .ready(let release) = phase, let staged = stagedApp,
              FileManager.default.fileExists(atPath: staged.path)
        else { return false }
        installTimer?.invalidate()
        phase = .installing(release)
        let target = Bundle.main.bundleURL
        let backup = Self.stagingRoot.appendingPathComponent("Brim-previous.app")
        let log = Self.stagingRoot.appendingPathComponent("install.log")
        let script = """
        pid="$1"; new="$2"; target="$3"; backup="$4"; relaunch="$5"
        while /bin/kill -0 "$pid" 2>/dev/null; do /bin/sleep 0.1; done
        /usr/bin/xattr -dr com.apple.quarantine "$new" 2>/dev/null
        /bin/rm -rf "$backup"
        if /bin/mv "$target" "$backup"; then
          if /bin/mv "$new" "$target"; then
            /bin/rm -rf "$backup"
            echo "installed $(date)"
          else
            /bin/mv "$backup" "$target"
            echo "couldn't move the new copy in; put the old one back"
          fi
        else
          echo "couldn't move the old copy aside"
        fi
        [ "$relaunch" = "1" ] && /usr/bin/open "$target"
        """
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        guard DetachedProcess.spawn("/bin/sh", ["-c", script, "brim-update", pid, staged.path, target.path, backup.path, relaunch ? "1" : "0"], log: log) else {
            phase = .available(release, reason: "Brim couldn't start the installer. Download it from GitHub.")
            return false
        }
        Prefs.set(AppInfo.version, "updates.previousVersion")
        Prefs.set(release.notes, "updates.notes")
        onEvent?(.installing(release))
        if quitAfter {
            // Long enough to see the notch say so.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { NSApp.terminate(nil) }
        }
        return true
    }

    private func announceIfJustUpdated() {
        let previous: String = Prefs.value("updates.previousVersion", "")
        guard !previous.isEmpty else { return }
        Prefs.set(nil, "updates.previousVersion")
        try? FileManager.default.removeItem(at: Self.stagingRoot)
        guard let from = ReleaseVersion(previous), let now = ReleaseVersion(AppInfo.version), now > from else { return }
        let notes: String = Prefs.value("updates.notes", "")
        Prefs.set(nil, "updates.notes")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            self?.onEvent?(.updated(version: AppInfo.version, notes: notes))
        }
    }

    // MARK: GitHub

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
        }

        let tagName: String
        let body: String?
        let htmlUrl: URL
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    /// "owner/name", from the repository link.
    private static var repository: String? {
        guard let url = AppInfo.repositoryURL, url.host == "github.com" else { return nil }
        let parts = url.path.split(separator: "/")
        return parts.count >= 2 ? "\(parts[0])/\(parts[1])" : nil
    }

    private static func fetchLatest(repository: String) async throws -> Release? {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Brim/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil } // no releases yet
        guard (200..<300).contains(status) else { throw UpdateError.message("GitHub answered \(status).") }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let latest = try decoder.decode(GitHubRelease.self, from: data)
        guard !latest.draft, !latest.prerelease, let version = ReleaseVersion(latest.tagName) else { return nil }
        let zip = latest.assets.first { $0.name.hasPrefix("Brim") && $0.name.hasSuffix(".zip") }
        let sums = latest.assets.first { $0.name == "SHA256SUMS.txt" }
        return Release(
            version: version.description,
            notes: latest.body ?? "",
            page: latest.htmlUrl,
            archive: zip?.browserDownloadUrl,
            archiveName: zip?.name ?? "",
            checksums: sums?.browserDownloadUrl
        )
    }

    // MARK: Checking the download

    nonisolated private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func expand(_ zip: URL, into folder: URL) throws -> URL {
        let destination = folder.appendingPathComponent("expanded", isDirectory: true)
        try? FileManager.default.removeItem(at: destination)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, destination.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw UpdateError.message("The download couldn't be unzipped.") }
        let app = destination.appendingPathComponent("Brim.app")
        guard FileManager.default.fileExists(atPath: app.path) else { throw UpdateError.message("The download has no Brim.app inside.") }
        return app
    }

    /// The new copy must be Brim, the version the release says, and signed by the same
    /// identity as this one — so a tampered download can't take Brim's place.
    private static func verify(_ app: URL, version: String) throws {
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.message("The download isn't Brim.")
        }
        let bundleVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard ReleaseVersion(bundleVersion) == ReleaseVersion(version) else {
            throw UpdateError.message("The download is version \(bundleVersion), not \(version).")
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError.message("The download isn't signed.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        let status = SecStaticCodeCheckValidity(code, flags, try requirement())
        guard status == errSecSuccess else {
            throw UpdateError.message("The download's signature doesn't match this copy of Brim (\(status)).")
        }
    }

    /// This copy's own designated requirement, so updates must be signed alike. A copy
    /// signed ad hoc has nothing stable to match, so it only asks for Brim's identifier.
    private static func requirement() throws -> SecRequirement {
        var me: SecCode?
        var mine: SecStaticCode?
        var designated: SecRequirement?
        var text: CFString?
        if SecCodeCopySelf([], &me) == errSecSuccess, let me,
           SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
           SecCodeCopyDesignatedRequirement(mine, [], &designated) == errSecSuccess, let designated,
           SecRequirementCopyString(designated, [], &text) == errSecSuccess,
           let text, !(text as String).contains("cdhash") {
            return designated
        }
        let identifier = Bundle.main.bundleIdentifier ?? "dev.brim.Brim"
        var fallback: SecRequirement?
        guard SecRequirementCreateWithString("identifier \"\(identifier)\"" as CFString, [], &fallback) == errSecSuccess, let fallback else {
            throw UpdateError.message("Couldn't check the signature.")
        }
        return fallback
    }
}

enum UpdateError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}

/// A download with progress, written straight to where it belongs.
private final class UpdateDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var lastReported = -1.0

    private init(destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    static func fetch(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let delegate = UpdateDownload(destination: destination, progress: progress)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.continuation = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        guard fraction - lastReported >= 0.02 || fraction >= 1 else { return }
        lastReported = fraction
        progress(fraction)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let response = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(response.statusCode) {
            finish(.failure(UpdateError.message("GitHub answered \(response.statusCode).")))
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(destination))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }

    private func finish(_ result: Result<URL, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

/// Starts a process in a session of its own, so it outlives Brim quitting.
enum DetachedProcess {
    @discardableResult
    static func spawn(_ path: String, _ arguments: [String], log: URL? = nil) -> Bool {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        let output = log?.path ?? "/dev/null"
        posix_spawn_file_actions_addopen(&actions, 1, output, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)

        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, path, &actions, &attributes, argv, environ)
        if result != 0 { Log.app.error("posix_spawn failed: \(result)") }
        return result == 0
    }
}
