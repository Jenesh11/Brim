import AppKit
import BrimCore
import Observation
import SwiftUI

/// Records a guided tour of Brim for the README: `Brim --demo <file.mov>`.
///
/// A full-screen stage covers the desktop (so nothing personal is on camera), Brim
/// drives its own notch through the features with captions, and the system
/// `screencapture` tool records the top of the screen. Demo data is used throughout — a
/// made-up track, sample to-dos — and every setting it touches is put back afterwards.
@MainActor
final class DemoDirector {
    private let env: AppEnvironment
    private let stage = DemoStageModel()
    private var stageWindow: NSWindow?
    private var recorder: Process?
    private var recorderInput: Pipe?

    /// The recorded area, in points from the top-left: the full width, 16:9.
    static func region(for screen: NSScreen) -> CGRect {
        CGRect(x: 0, y: 0, width: screen.frame.width, height: (screen.frame.width * 9 / 16).rounded())
    }

    init(env: AppEnvironment) {
        self.env = env
    }

    private var settings: AppSettings { env.settings }
    private var notch: NotchModel { env.notch }

    func run(recordingTo output: URL?) async {
        guard let screen = NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.screens.first else { return }
        let saved = SavedSettings(settings)
        settings.syncedLyrics = false
        settings.prompterHideFromSharing = false
        settings.hideFromScreenCapture = false
        settings.notchMaterial = .black
        settings.peekOnHover = true
        settings.lockWallpaper = .artwork
        settings.lockGlassCard = true
        settings.lockBatteryCard = true
        settings.lockScreenMusic = true

        // Keep the pointer out of the shot: park it below the recorded area and hide it
        // (hiding only works while Brim is the active app).
        CGWarpMouseCursorPosition(CGPoint(x: screen.frame.width - 40, y: screen.frame.height - 30))
        NSApp.activate(ignoringOtherApps: true)

        showStage(on: screen)
        try? await sleep(1.2)
        CGDisplayHideCursor(CGMainDisplayID())
        if let output { startRecording(output, region: Self.region(for: screen)) }
        try? await sleep(1.0)

        await scenes()

        if output != nil { await stopRecording() }
        notch.isPinned = false
        notch.close()
        env.todo.endDemo()
        env.timer.stop()
        saved.restore(settings)
        stageWindow?.orderOut(nil)
        CGDisplayShowCursor(CGMainDisplayID())
        env.nowPlaying.start()
    }

    // MARK: Scenes

    private func scenes() async {
        let artwork = Self.demoArtwork()
        let track = NowPlayingSnapshot(
            title: "Afterglow",
            artist: "Brim Sessions",
            album: "Filled to the Brim",
            duration: 214,
            elapsedAtTimestamp: 31,
            timestamp: Date(),
            playbackRate: 1,
            isPlaying: true
        )

        // 1 · Hello
        stage.caption = nil
        stage.mode = .wallpaper
        env.activities.playGreeting()
        try? await sleep(3.4)
        caption("Meet Brim — your MacBook's notch, filled to the brim")
        try? await sleep(2.4)

        // 2 · Live activity
        caption("Music lives on the closed notch")
        if let data = artwork.pngData { env.nowPlaying.showDemoTrack(track, artwork: data) }
        try? await sleep(2.6)
        env.activities.show(.trackChanged)
        try? await sleep(3.0)

        // 3 · Peek and open
        caption("Hover to peek at a mini player")
        notch.peek()
        try? await sleep(3.2)
        notch.close()
        try? await sleep(0.6)
        caption("Click to open")
        notch.isPinned = true
        notch.open(.home)
        try? await sleep(3.2)
        notch.select(.nowPlaying)
        try? await sleep(2.6)

        // 4 · Utilities
        caption("Calculator — percentages, units and currencies as you type")
        env.calculator.input = ""
        notch.select(.calculator)
        try? await sleep(0.7)
        await type("1,250 * 18% + 40") { self.env.calculator.input = $0 }
        try? await sleep(1.4)
        await type("30cm in ft") { self.env.calculator.input = $0 }
        try? await sleep(1.6)
        env.calculator.input = ""

        caption("Every emoji, typed right where you're writing")
        env.demo.emojiQuery = ""
        notch.select(.emoji)
        try? await sleep(0.9)
        await type("heart") { self.env.demo.emojiQuery = $0 }
        try? await sleep(1.6)
        env.demo.emojiQuery = ""

        caption("Quick Search with ten engines")
        env.quickSearch.query = ""
        notch.select(.quickSearch)
        try? await sleep(0.7)
        await type("best coffee in lisbon") { self.env.quickSearch.query = $0 }
        for engine in ["duckduckgo", "perplexity", "youtube"] {
            try? await sleep(0.55)
            withAnimation(Motion.animation(.micro, settings)) { settings.searchEngine = engine }
        }
        try? await sleep(1.0)
        env.quickSearch.query = ""

        caption("Instant translation")
        settings.translateSource = ""
        settings.translateTarget = "es"
        settings.translateEngine = "online"
        env.demo.translateInput = ""
        notch.select(.translate)
        try? await sleep(0.7)
        await type("Good morning! The coffee here is wonderful.", delay: 0.035) { self.env.demo.translateInput = $0 }
        try? await sleep(2.2)
        env.demo.translateInput = ""

        // 5 · Productivity
        caption("A to-do list that lives in the notch")
        env.todo.beginDemo(["Coffee with Sam", "Record the demo", "Ship Brim 1.0"])
        notch.select(.todo)
        try? await sleep(1.4)
        if let item = env.todo.open.first(where: { $0.title == "Record the demo" }) {
            withAnimation(Motion.animation(.content, settings)) { env.todo.toggle(item) }
        }
        try? await sleep(2.0)

        caption("A teleprompter right under your camera")
        env.prompter.selectedID = env.prompter.scripts.first?.id
        notch.select(.prompter)
        try? await sleep(1.0)
        env.prompter.start(wpm: 190)
        try? await sleep(4.2)
        env.prompter.stop()

        caption("A real terminal")
        env.terminal.startIfNeeded(shell: settings.terminalShell)
        env.terminal.write("PROMPT='%F{magenta}brim%f %F{cyan}%1~%f %# '; clear\n")
        try? await sleep(1.0)
        notch.select(.terminal)
        try? await sleep(0.8)
        await type("echo \"Hello from the notch 👋\"") { self.env.terminal.input = $0 }
        env.terminal.submit(shell: settings.terminalShell)
        try? await sleep(0.9)
        await type("cal") { self.env.terminal.input = $0 }
        env.terminal.submit(shell: settings.terminalShell)
        try? await sleep(2.2)

        caption("Your apps and Focus modes, one click away")
        notch.select(.launcher)
        try? await sleep(2.0)
        notch.select(.focus)
        try? await sleep(2.0)

        caption("Twenty-one tabs — pin the ones you love")
        notch.toggleOverlay(.tabs)
        try? await sleep(2.8)
        notch.showOverlay(nil)
        try? await sleep(0.4)

        // 6 · Closed-notch notices
        caption("Volume, battery and timers on the closed notch")
        notch.isPinned = false
        notch.close()
        try? await sleep(0.7)
        for level: Float in [0.35, 0.5, 0.65, 0.8] {
            env.activities.show(.volume(level: level, muted: false))
            try? await sleep(0.35)
        }
        try? await sleep(1.0)
        env.activities.show(.charging(level: 86, isCharging: true))
        try? await sleep(2.4)
        env.timer.startCountdown(seconds: 25 * 60)
        env.activities.dismiss()
        try? await sleep(2.6)
        env.timer.stop()

        // 7 · Liquid Glass
        caption("Black — or Liquid Glass")
        stage.mode = .vivid
        try? await sleep(0.6)
        settings.notchMaterial = .liquidGlass
        notch.isPinned = true
        notch.open(.home)
        try? await sleep(2.8)
        notch.select(.launcher)
        try? await sleep(2.4)
        notch.isPinned = false
        notch.close()
        try? await sleep(0.8)
        settings.notchMaterial = .black

        // 8 · Lock screen
        caption("Album art on the lock screen, with glass controls")
        stage.lockArtwork = env.lockWallpaper.image
        env.lockScreenController?.previewForDemo(artwork: artwork, seconds: 5.2)
        try? await sleep(0.1)
        stage.lockArtwork = env.lockWallpaper.image
        stage.mode = .lock
        try? await sleep(5.8)

        // 9 · Outro
        stage.caption = nil
        stage.mode = .outro
        try? await sleep(4.0)
    }

    private func caption(_ text: String) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { stage.caption = text }
    }

    private func type(_ text: String, delay: Double = 0.06, _ set: @escaping (String) -> Void) async {
        var typed = ""
        for character in text {
            typed.append(character)
            set(typed)
            try? await sleep(delay)
        }
    }

    private func sleep(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    // MARK: Stage

    private func showStage(on screen: NSScreen) {
        let window = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        window.isOpaque = true
        window.backgroundColor = .black
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.hasShadow = false
        let hosting = NSHostingView(rootView: DemoStageView(region: Self.region(for: screen))
            .environment(stage)
            .environment(\.colorScheme, .dark))
        window.contentView = hosting
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        stageWindow = window
    }

    // MARK: Recording

    private func startRecording(_ url: URL, region: CGRect) {
        try? FileManager.default.removeItem(at: url)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-v", "-x", "-R\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))", url.path]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            recorder = process
            recorderInput = input
        } catch {
            NSLog("Brim demo: couldn't start recording: \(error)")
        }
    }

    private func stopRecording() async {
        guard let recorder else { return }
        // screencapture finishes the movie when it reads a key press.
        try? recorderInput?.fileHandleForWriting.write(contentsOf: Data("\n".utf8))
        for _ in 0..<40 where recorder.isRunning {
            try? await sleep(0.1)
        }
        if recorder.isRunning { recorder.interrupt() }
        for _ in 0..<30 where recorder.isRunning {
            try? await sleep(0.1)
        }
    }

    // MARK: Demo artwork

    /// Original cover art for the made-up track: warm light over deep violet.
    static func demoArtwork() -> NSImage {
        let size = CGSize(width: 900, height: 900)
        let image = NSImage(size: size)
        image.lockFocus()
        guard let context = NSGraphicsContext.current?.cgContext else { image.unlockFocus(); return image }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, a])! }
        let background = CGGradient(colorsSpace: space, colors: [c(0.13, 0.05, 0.25), c(0.42, 0.10, 0.38), c(0.95, 0.42, 0.30)] as CFArray, locations: [0, 0.55, 1])!
        context.drawLinearGradient(background, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
        let sun = CGGradient(colorsSpace: space, colors: [c(1, 0.86, 0.45), c(1, 0.5, 0.35, 0.9), c(1, 0.4, 0.4, 0)] as CFArray, locations: [0, 0.35, 1])!
        context.drawRadialGradient(sun, startCenter: CGPoint(x: 560, y: 380), startRadius: 0, endCenter: CGPoint(x: 560, y: 380), endRadius: 430, options: [])
        let haze = CGGradient(colorsSpace: space, colors: [c(0.55, 0.35, 1, 0.55), c(0.55, 0.35, 1, 0)] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(haze, startCenter: CGPoint(x: 180, y: 720), startRadius: 0, endCenter: CGPoint(x: 180, y: 720), endRadius: 380, options: [])
        // Horizon lines.
        for index in 0..<7 {
            let y = 200 - CGFloat(index) * 24
            context.setFillColor(c(0.08, 0.03, 0.15, 0.35 + CGFloat(index) * 0.08))
            context.fill(CGRect(x: 0, y: y, width: size.width, height: 10 + CGFloat(index) * 2))
        }
        image.unlockFocus()
        return image
    }
}

private extension NSImage {
    var pngData: Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

/// Settings the demo changes, put back when it ends.
private struct SavedSettings {
    let syncedLyrics: Bool
    let prompterHideFromSharing: Bool
    let hideFromScreenCapture: Bool
    let notchMaterial: NotchMaterial
    let peekOnHover: Bool
    let lockWallpaper: LockWallpaperStyle
    let lockGlassCard: Bool
    let lockBatteryCard: Bool
    let lockScreenMusic: Bool
    let searchEngine: String
    let translateSource: String
    let translateTarget: String
    let translateEngine: String

    @MainActor
    init(_ settings: AppSettings) {
        syncedLyrics = settings.syncedLyrics
        prompterHideFromSharing = settings.prompterHideFromSharing
        hideFromScreenCapture = settings.hideFromScreenCapture
        notchMaterial = settings.notchMaterial
        peekOnHover = settings.peekOnHover
        lockWallpaper = settings.lockWallpaper
        lockGlassCard = settings.lockGlassCard
        lockBatteryCard = settings.lockBatteryCard
        lockScreenMusic = settings.lockScreenMusic
        searchEngine = settings.searchEngine
        translateSource = settings.translateSource
        translateTarget = settings.translateTarget
        translateEngine = settings.translateEngine
    }

    @MainActor
    func restore(_ settings: AppSettings) {
        settings.syncedLyrics = syncedLyrics
        settings.prompterHideFromSharing = prompterHideFromSharing
        settings.hideFromScreenCapture = hideFromScreenCapture
        settings.notchMaterial = notchMaterial
        settings.peekOnHover = peekOnHover
        settings.lockWallpaper = lockWallpaper
        settings.lockGlassCard = lockGlassCard
        settings.lockBatteryCard = lockBatteryCard
        settings.lockScreenMusic = lockScreenMusic
        settings.searchEngine = searchEngine
        settings.translateSource = translateSource
        settings.translateTarget = translateTarget
        settings.translateEngine = translateEngine
    }
}

// MARK: - Stage

@MainActor
@Observable
final class DemoStageModel {
    enum Mode { case wallpaper, vivid, lock, outro }
    var mode: Mode = .wallpaper
    var caption: String?
    var lockArtwork: NSImage?
}

/// What's behind the notch in the demo: a calm wallpaper, a vivid one for the glass, the
/// lock screen, and the closing title. Captions sit in the lower part of the frame.
private struct DemoStageView: View {
    let region: CGRect
    @Environment(DemoStageModel.self) private var stage

    var body: some View {
        ZStack(alignment: .top) {
            background
                .animation(.easeInOut(duration: 0.9), value: stage.mode)
            if stage.mode != .lock && stage.mode != .outro {
                MenuBarStrip()
                    .transition(.opacity)
            }
            if stage.mode == .lock {
                LockClock()
                    .padding(.top, 130)
                    .transition(.opacity)
            }
            if stage.mode == .outro {
                Outro()
                    .frame(width: region.width, height: region.height)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            if let caption = stage.caption {
                Text(caption)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(.black.opacity(0.45)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 6)
                    .id(caption)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 14)),
                        removal: .opacity.combined(with: .offset(y: -10))
                    ))
                    .frame(width: region.width)
                    .padding(.top, region.height - 118)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeInOut(duration: 0.6), value: stage.mode)
    }

    @ViewBuilder
    private var background: some View {
        switch stage.mode {
        case .wallpaper, .outro:
            Blobs(colors: [Color(red: 0.36, green: 0.22, blue: 0.75), Color(red: 0.12, green: 0.36, blue: 0.75), Color(red: 0.85, green: 0.35, blue: 0.45)], base: Color(red: 0.04, green: 0.04, blue: 0.09))
        case .vivid:
            Blobs(colors: [Color(red: 1.0, green: 0.55, blue: 0.2), Color(red: 0.95, green: 0.25, blue: 0.55), Color(red: 0.2, green: 0.6, blue: 1.0)], base: Color(red: 0.18, green: 0.08, blue: 0.3))
        case .lock:
            if let artwork = stage.lockArtwork {
                Image(nsImage: artwork).resizable().ignoresSafeArea()
            } else {
                Color.black
            }
        }
    }
}

private struct Blobs: View {
    let colors: [Color]
    let base: Color

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                base
                Circle().fill(colors[0]).frame(width: w * 0.55).blur(radius: 140).offset(x: -w * 0.25, y: -h * 0.05)
                Circle().fill(colors[1]).frame(width: w * 0.5).blur(radius: 150).offset(x: w * 0.28, y: h * 0.12)
                Circle().fill(colors[2]).frame(width: w * 0.35).blur(radius: 130).offset(x: w * 0.02, y: h * 0.38)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
    }
}

/// A minimal menu bar so the notch sits where it does on a real screen.
private struct MenuBarStrip: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 18) {
                Image(systemName: "apple.logo").font(.system(size: 14, weight: .semibold))
                Text("Brim").font(.system(size: 13.5, weight: .bold))
                Text("File").font(.system(size: 13.5))
                Text("Edit").font(.system(size: 13.5))
                Text("View").font(.system(size: 13.5))
                Spacer()
                Image(systemName: "wifi").font(.system(size: 13, weight: .semibold))
                Image(systemName: "battery.75percent").font(.system(size: 15))
                Text(context.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .font(.system(size: 13.5, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 22)
            .frame(height: 37)
            .background(Color.black.opacity(0.18))
        }
    }
}

private struct LockClock: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 2) {
                Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
                Text(context.date.formatted(.dateTime.hour().minute()).replacingOccurrences(of: " AM", with: "").replacingOccurrences(of: " PM", with: ""))
                    .font(.system(size: 112, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .shadow(color: .black.opacity(0.25), radius: 16, y: 4)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct Outro: View {
    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 150, height: 150)
                .shadow(color: Color(red: 1, green: 0.35, blue: 0.5).opacity(0.45), radius: 40, y: 10)
            Text("Brim")
                .font(.system(size: 64, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Your MacBook's notch, filled to the brim.")
                .font(.system(size: 26, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
            Text("Free and open source")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 6)
        }
    }
}
