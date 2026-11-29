import AppKit
import AVFoundation
import Observation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Teleprompter scripts and playback. Reading happens right under the camera, so your
/// eyes stay near the lens on calls and recordings.
@MainActor
@Observable
final class PrompterStore {
    struct Script: Identifiable, Codable, Equatable {
        var id = UUID()
        var title: String
        var text: String
        var updated = Date()

        var wordCount: Int { text.split { $0.isWhitespace || $0.isNewline }.count }
    }

    enum Speed: Int, CaseIterable, Identifiable {
        case slow = 110
        case normal = 150
        case fast = 190
        case sprint = 240

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .slow: "Slow"
            case .normal: "Normal"
            case .fast: "Fast"
            case .sprint: "Sprint"
            }
        }
    }

    private(set) var scripts: [Script] = JSONStore.load("prompter.json", as: [Script].self) ?? [PrompterStore.welcome]
    var selectedID: UUID?

    // Playback
    private(set) var isRunning = false
    private(set) var isPaused = false
    /// Scroll progress in points.
    private(set) var offset: CGFloat = 0
    /// Height of the laid-out script, reported by the reading view.
    var contentHeight: CGFloat = 1
    var viewportHeight: CGFloat = 1
    var voicePacing = false
    private(set) var isSpeaking = false
    private(set) var micLevel: Float = 0

    @ObservationIgnored private var lastTick: Date?
    @ObservationIgnored private var tickTimer: Timer?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var lastVoice = Date.distantPast

    private static let welcome = Script(
        title: "Welcome to the Teleprompter",
        text: """
        Hi, and welcome! This text scrolls right under your camera, so your eyes stay close to the lens while you read.

        Choose a speed below, or turn on voice pacing: the script then moves only while you're speaking and waits when you pause.

        Hover over the text to pause, scroll to nudge it, and press Space to play or pause. Press Escape to stop.

        Paste your own script, or import a text, Word, RTF or PDF file.
        """
    )

    var selected: Script? {
        scripts.first { $0.id == selectedID } ?? scripts.first
    }

    var progress: Double {
        let travel = max(1, contentHeight - viewportHeight * 0.4)
        return min(1, Double(offset / travel))
    }

    // MARK: Scripts

    func newScript() {
        let script = Script(title: "Untitled Script", text: "")
        scripts.insert(script, at: 0)
        selectedID = script.id
        save()
    }

    func update(_ text: String) {
        guard let index = scripts.firstIndex(where: { $0.id == selected?.id }) else { return }
        scripts[index].text = text
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        scripts[index].title = firstLine.isEmpty ? "Untitled Script" : String(firstLine.prefix(48))
        scripts[index].updated = Date()
        save()
    }

    func delete(_ script: Script) {
        scripts.removeAll { $0.id == script.id }
        if scripts.isEmpty { scripts = [Script(title: "Untitled Script", text: "")] }
        if selectedID == script.id { selectedID = scripts.first?.id }
        save()
    }

    func importFile() {
        let panel = NSOpenPanel()
        panel.title = "Import Script"
        panel.allowedContentTypes = [.plainText, .rtf, .rtfd, .pdf, UTType("org.openxmlformats.wordprocessingml.document") ?? .data, .html, UTType("net.daringfireball.markdown") ?? .plainText]
        panel.allowsMultipleSelection = false
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.load(url) }
        }
    }

    private func load(_ url: URL) {
        var text: String?
        if url.pathExtension.lowercased() == "pdf" {
            text = PDFDocument(url: url)?.string
        } else if let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) {
            text = attributed.string
        } else {
            text = try? String(contentsOf: url, encoding: .utf8)
        }
        guard let text, !text.isEmpty else { return }
        let script = Script(title: url.deletingPathExtension().lastPathComponent, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        scripts.insert(script, at: 0)
        selectedID = script.id
        save()
    }

    private func save() {
        JSONStore.save(scripts, "prompter.json")
    }

    // MARK: Playback

    func start(wpm: Int) {
        guard selected?.text.isEmpty == false else { return }
        offset = 0
        isRunning = true
        isPaused = false
        lastTick = nil
        tickTimer?.invalidate()
        // 60 Hz is plenty for text and keeps the work tiny.
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(wpm: wpm) }
        }
        RunLoop.main.add(tickTimer!, forMode: .common)
        if voicePacing { startListening() }
    }

    func restartTimer(wpm: Int) {
        guard isRunning else { return }
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(wpm: wpm) }
        }
        RunLoop.main.add(tickTimer!, forMode: .common)
    }

    func stop() {
        isRunning = false
        isPaused = false
        tickTimer?.invalidate()
        tickTimer = nil
        stopListening()
    }

    func togglePause() {
        isPaused.toggle()
        lastTick = nil
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        lastTick = nil
    }

    func nudge(by points: CGFloat) {
        offset = min(max(0, offset + points), max(0, contentHeight))
    }

    func rewind() {
        offset = 0
        lastTick = nil
    }

    private func tick(wpm: Int) {
        let now = Date()
        defer { lastTick = now }
        guard isRunning, let last = lastTick else { return }
        let paused = isPaused || (voicePacing && !isSpeaking)
        guard !paused, let script = selected else { return }
        // Points per second so the whole script takes words ÷ wpm minutes.
        let minutes = max(0.1, Double(script.wordCount) / Double(max(60, wpm)))
        let pointsPerSecond = contentHeight / CGFloat(minutes * 60)
        offset = min(offset + pointsPerSecond * CGFloat(now.timeIntervalSince(last)), contentHeight)
        if offset >= contentHeight - 1 { isPaused = true }
    }

    // MARK: Voice pacing

    func setVoicePacing(_ on: Bool) {
        voicePacing = on
        if on, isRunning { startListening() } else { stopListening() }
    }

    private func startListening() {
        guard engine == nil else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { [weak self] in
                    if granted { self?.startListening() } else { self?.voicePacing = false }
                }
            }
            return
        case .authorized:
            break
        default:
            voicePacing = false
            return
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            var sum: Float = 0
            for index in 0..<count { sum += channel[index] * channel[index] }
            let rms = sqrt(sum / Float(max(1, count)))
            DispatchQueue.main.async { self?.hear(rms) }
        }
        do {
            try engine.start()
            self.engine = engine
        } catch {
            input.removeTap(onBus: 0)
            voicePacing = false
        }
    }

    private func hear(_ level: Float) {
        micLevel = level
        if level > 0.018 { lastVoice = Date() }
        // Keep moving through short gaps between words.
        let speaking = Date().timeIntervalSince(lastVoice) < 0.9
        if speaking != isSpeaking { isSpeaking = speaking }
    }

    private func stopListening() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        isSpeaking = false
        micLevel = 0
    }
}
