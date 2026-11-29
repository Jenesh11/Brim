import AppKit
import os
import SwiftUI

enum Log {
    static let app = Logger(subsystem: "dev.brim.Brim", category: "App")
    static let notch = Logger(subsystem: "dev.brim.Brim", category: "Notch")
    static let media = Logger(subsystem: "dev.brim.Brim", category: "Media")
    static let lock = Logger(subsystem: "dev.brim.Brim", category: "LockScreen")
    static let clipboard = Logger(subsystem: "dev.brim.Brim", category: "Clipboard")
}

enum AppInfo {
    static let name = "Brim"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
    /// Set once the project has a public repository.
    static let repositoryURL: URL? = nil

    /// Brim's folder in Application Support, created on first use.
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Brim", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    var isBuiltIn: Bool {
        displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false
    }

    /// Height of the menu bar on this screen.
    var menuBarHeight: CGFloat {
        let inset = frame.maxY - visibleFrame.maxY
        return inset > 0 ? inset : 24
    }
}

extension NSImage {
    /// A vivid average colour, lifted so it still glows on black. Used to tint the
    /// visualizer and artwork glow.
    func vividAverageColor() -> NSColor? {
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // Weight saturated pixels more, so a colourful cover on a grey background still
        // yields its colour rather than mud.
        var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[index]) / 255
            let g = Double(pixels[index + 1]) / 255
            let b = Double(pixels[index + 2]) / 255
            let saturation = max(r, g, b) - min(r, g, b)
            let w = 0.15 + saturation * saturation * 4
            red += r * w
            green += g * w
            blue += b * w
            weight += w
        }
        guard weight > 0 else { return nil }
        let average = NSColor(srgbRed: red / weight, green: green / weight, blue: blue / weight, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: min(1, saturation * 1.2), brightness: max(0.62, min(1, brightness * 1.25)), alpha: 1)
    }

    /// PNG data, downscaled so the longest side is at most `maxDimension` pixels.
    func pngData(maxDimension: CGFloat) -> Data? {
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let scale = min(1, maxDimension / max(width, height))
        let target = CGSize(width: max(1, (width * scale).rounded()), height: max(1, (height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(target.width),
            pixelsHigh: Int(target.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(cgImage: cgImage, size: target).draw(in: CGRect(origin: .zero, size: target))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}

extension NSColor {
    var hexString: String {
        let color = usingColorSpace(.sRGB) ?? self
        let r = Int((color.redComponent * 255).rounded())
        let g = Int((color.greenComponent * 255).rounded())
        let b = Int((color.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

extension NSWorkspace {
    func appName(for bundleIdentifier: String) -> String? {
        guard let url = urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func appIcon(for bundleIdentifier: String) -> NSImage? {
        guard let url = urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        return icon(forFile: url.path)
    }
}

/// Plays one of the built-in macOS alert sounds.
enum SystemSound {
    static func play(_ name: String, volume: Float = 0.6) {
        guard let sound = NSSound(named: NSSound.Name(name)) else { return }
        sound.volume = volume
        sound.play()
    }
}

/// Fires light trackpad haptics when the user has them enabled.
@MainActor
enum Haptics {
    static func tap(_ settings: AppSettings, _ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
        guard settings.hapticFeedback else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}

/// Re-runs `apply` whenever any observable value it reads changes. Lets AppKit
/// controllers react to `@Observable` state without Combine.
@MainActor
func observeContinuously(_ apply: @escaping @MainActor () -> Void) {
    withObservationTracking {
        apply()
    } onChange: {
        DispatchQueue.main.async {
            observeContinuously(apply)
        }
    }
}
