import AppKit
import Observation
import Vision

/// Screenshots, window captures, text capture (on-device OCR) and screen recording, built
/// on the system `screencapture` tool so captures look and behave exactly like macOS's own.
@MainActor
@Observable
final class CaptureService {
    enum Event {
        case saved(URL, isVideo: Bool)
        case copiedText(lines: Int)
        case noText
        case recordingStarted
        case needsPermission
        case failed(String)
    }

    private(set) var isRecording = false
    private(set) var recordingStartedAt: Date?

    @ObservationIgnored var onEvent: ((Event) -> Void)?
    @ObservationIgnored private var recorder: Process?
    @ObservationIgnored private var recorderInput: Pipe?
    @ObservationIgnored private var recordingURL: URL?

    private static let tool = URL(fileURLWithPath: "/usr/sbin/screencapture")

    /// Where macOS saves screenshots (Screenshot app › Options › Save to), or the Desktop.
    static var saveFolder: URL {
        if let location = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            let url = URL(fileURLWithPath: (location as NSString).expandingTildeInPath, isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    // MARK: Stills

    func captureScreenshot() {
        let url = Self.newFileURL(prefix: "Screenshot", ext: "png")
        run(["-i", "-x", url.path]) { [weak self] in self?.finishedStill(url) }
    }

    /// A single window or menu, without its shadow.
    func captureElement() {
        let url = Self.newFileURL(prefix: "Screenshot", ext: "png")
        run(["-i", "-W", "-o", "-x", url.path]) { [weak self] in self?.finishedStill(url) }
    }

    /// Select an area; any text in it is recognised on this Mac and copied.
    func captureText() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("brim-ocr-\(UUID().uuidString).png")
        run(["-i", "-s", "-x", url.path]) { [weak self] in
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            Task.detached(priority: .userInitiated) {
                let lines = Self.recognizeText(in: url)
                try? FileManager.default.removeItem(at: url)
                await MainActor.run {
                    guard let self else { return }
                    if lines.isEmpty {
                        self.onEvent?(.noText)
                    } else {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
                        self.onEvent?(.copiedText(lines: lines.count))
                    }
                }
            }
        }
    }

    // MARK: Recording

    /// Records the main display until `stopRecording()`.
    func recordWholeScreen() {
        guard !isRecording, ensurePermission() else { return }
        let url = Self.newFileURL(prefix: "Screen Recording", ext: "mov")
        let process = Process()
        process.executableURL = Self.tool
        process.arguments = ["-v", "-k", "-x", url.path]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.recordingEnded() }
        }
        do {
            try process.run()
        } catch {
            onEvent?(.failed("Couldn't start recording"))
            return
        }
        recorder = process
        recorderInput = input
        recordingURL = url
        isRecording = true
        recordingStartedAt = Date()
        onEvent?(.recordingStarted)
    }

    /// Opens the system capture toolbar in video mode to record a chosen area.
    func recordArea() {
        guard ensurePermission() else { return }
        run(["-i", "-U", "-J", "video"], completion: nil)
    }

    func stopRecording() {
        guard let recorder, recorder.isRunning else { return }
        // screencapture stops when it reads a key; interrupt as a fallback.
        try? recorderInput?.fileHandleForWriting.write(contentsOf: Data("q\n".utf8))
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak recorder] in
            if recorder?.isRunning == true { recorder?.interrupt() }
        }
    }

    private func recordingEnded() {
        isRecording = false
        recordingStartedAt = nil
        recorder = nil
        recorderInput = nil
        if let url = recordingURL, FileManager.default.fileExists(atPath: url.path) {
            onEvent?(.saved(url, isVideo: true))
        }
        recordingURL = nil
    }

    // MARK: Helpers

    private func finishedStill(_ url: URL) {
        // Cancelling the selection leaves no file; that's not an error.
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        onEvent?(.saved(url, isVideo: false))
    }

    private func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        onEvent?(.needsPermission)
        return false
    }

    private func run(_ arguments: [String], completion: (@MainActor () -> Void)?) {
        let process = Process()
        process.executableURL = Self.tool
        process.arguments = arguments
        process.terminationHandler = { _ in
            guard let completion else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { completion() } }
        }
        do {
            try process.run()
        } catch {
            onEvent?(.failed("Couldn't open the capture tool"))
        }
    }

    private static func newFileURL(prefix: String, ext: String) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return saveFolder.appendingPathComponent("\(prefix) \(formatter.string(from: Date())).\(ext)")
    }

    private nonisolated static func recognizeText(in url: URL) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(url: url)
        try? handler.perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
}
