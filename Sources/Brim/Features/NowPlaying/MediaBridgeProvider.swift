import BrimCore
import Foundation

/// Reads system-wide Now Playing through the bundled media bridge, which runs inside
/// Apple's `/usr/bin/perl` (see `Bridge/BrimMediaBridge.m` for why). Restarts the helper
/// with backoff if it exits, and gives up to the AppleScript provider after repeated
/// failures.
final class MediaBridgeProvider: NowPlayingProvider {
    var onUpdate: ((NowPlayingSnapshot?, Data?) -> Void)?
    var onUnavailable: (() -> Void)?
    let name = "System Now Playing"

    private let scriptURL: URL
    private let libraryURL: URL
    private let ioQueue = DispatchQueue(label: "dev.brim.media-bridge")
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var stopped = true
    private var consecutiveFailures = 0
    private var lastLaunch = Date.distantPast

    static func makeIfAvailable() -> MediaBridgeProvider? {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("MediaBridge", isDirectory: true) else { return nil }
        let script = folder.appendingPathComponent("media-bridge.pl")
        let library = folder.appendingPathComponent("libBrimMediaBridge.dylib")
        let files = FileManager.default
        guard files.fileExists(atPath: script.path), files.fileExists(atPath: library.path),
              files.isExecutableFile(atPath: "/usr/bin/perl")
        else { return nil }
        return MediaBridgeProvider(scriptURL: script, libraryURL: library)
    }

    private init(scriptURL: URL, libraryURL: URL) {
        self.scriptURL = scriptURL
        self.libraryURL = libraryURL
    }

    func start() {
        stopped = false
        launch()
    }

    func stop() {
        stopped = true
        try? input?.close()
        process?.terminate()
        process = nil
        input = nil
    }

    func send(_ command: MediaCommand) {
        write("cmd \(command.rawValue)\n")
    }

    func seek(to seconds: TimeInterval) {
        write("seek \(String(format: "%.3f", seconds))\n")
    }

    private func write(_ line: String) {
        let handle = input
        ioQueue.async {
            try? handle?.write(contentsOf: Data(line.utf8))
        }
    }

    private func launch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [scriptURL.path, libraryURL.path]
        let output = Pipe()
        let input = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            self?.ioQueue.async { self?.consume(data) }
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            DispatchQueue.main.async { self?.handleExit(status: status) }
        }

        do {
            try process.run()
            self.process = process
            self.input = input.fileHandleForWriting
            lastLaunch = Date()
        } catch {
            Log.media.error("Couldn't start media bridge: \(error.localizedDescription, privacy: .public)")
            onUnavailable?()
        }
    }

    /// Runs on `ioQueue`.
    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty, let message = MediaBridgeMessage.decode(line: Data(line)) else { continue }
            route(message)
        }
    }

    private func route(_ message: MediaBridgeMessage) {
        switch message.type {
        case "nowPlaying":
            let snapshot = message.snapshot
            let artwork = message.artwork.flatMap { Data(base64Encoded: $0) }
            DispatchQueue.main.async { [weak self] in
                self?.consecutiveFailures = 0
                self?.onUpdate?(snapshot, artwork)
            }
        case "error":
            Log.media.error("Media bridge: \(message.message ?? "unknown error", privacy: .public)")
            DispatchQueue.main.async { [weak self] in
                self?.stopped = true
                self?.onUnavailable?()
            }
        default:
            break
        }
    }

    private func handleExit(status: Int32) {
        process = nil
        input = nil
        guard !stopped else { return }
        // A helper that ran for a while and then died is a blip; one that dies at once
        // is broken.
        if Date().timeIntervalSince(lastLaunch) > 30 { consecutiveFailures = 0 }
        consecutiveFailures += 1
        Log.media.notice("Media bridge exited (\(status)); restart \(self.consecutiveFailures)")
        guard consecutiveFailures < 5 else {
            onUnavailable?()
            return
        }
        let delay = min(30, pow(2, Double(consecutiveFailures - 1)))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.stopped else { return }
            self.launch()
        }
    }
}
