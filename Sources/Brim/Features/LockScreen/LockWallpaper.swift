import AppKit
import CoreImage
import Observation

/// Turns the album art into the lock-screen wallpaper while the Mac is locked.
///
/// The lock screen draws the desktop picture underneath its own clock and password
/// field, so Brim sets the artwork as the desktop picture when the Mac locks and puts
/// your own picture back the moment it unlocks. What was there is saved first (in
/// preferences, per display), so even if Brim quits while locked it restores your
/// wallpaper the next time it starts.
@MainActor
@Observable
final class LockWallpaper {
    private struct Saved: Codable {
        let display: UInt32
        let path: String
        let scaling: Int?
        let clipping: Bool?
    }

    /// The picture currently on the lock screen, at the built-in screen's size. The glass
    /// cards draw a blurred crop of it so they match exactly.
    private(set) var image: NSImage?
    @ObservationIgnored private var appliedArtwork: NSImage?

    private static let backupKey = "lockWallpaperBackup"
    private static var folder: URL {
        let url = AppInfo.supportDirectory.appendingPathComponent("LockWallpaper", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    var isApplied: Bool { Prefs.store.data(forKey: Self.backupKey) != nil }

    /// Sets the artwork as every display's desktop picture.
    func apply(_ artwork: NSImage, style: LockWallpaperStyle, dim: Double) {
        guard style != .off else { return }
        if appliedArtwork === artwork, isApplied { return }
        backUpIfNeeded()
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        for screen in NSScreen.screens {
            guard let composed = Self.compose(artwork, for: screen, style: style, dim: dim) else { continue }
            // A new file name each time, or the system may keep showing a cached picture.
            let url = Self.folder.appendingPathComponent("lock-\(screen.displayID ?? 0)-\(stamp).jpg")
            guard let data = composed.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else { continue }
            do {
                try data.write(to: url, options: .atomic)
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                    .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
                    .allowClipping: true,
                ])
                if screen.isBuiltIn || image == nil || screen == NSScreen.screens.first {
                    let nsImage = NSImage(size: screen.frame.size)
                    nsImage.addRepresentation(composed)
                    image = nsImage
                }
                LockLog.write("wallpaper set on display \(screen.displayID ?? 0)")
            } catch {
                LockLog.write("wallpaper failed: \(error.localizedDescription)")
            }
        }
        appliedArtwork = artwork
        removeOldFiles(keeping: stamp)
    }

    /// Demo mode: prepares the picture the glass cards blur, without touching the desktop.
    func showPreviewOnly(_ artwork: NSImage, style: LockWallpaperStyle, dim: Double) {
        guard let screen = NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.screens.first,
              let composed = Self.compose(artwork, for: screen, style: style == .off ? .artwork : style, dim: dim)
        else { return }
        let nsImage = NSImage(size: screen.frame.size)
        nsImage.addRepresentation(composed)
        image = nsImage
    }

    func clearPreview() {
        if !isApplied { image = nil }
    }

    /// Puts each display's own picture back.
    func restore() {
        guard let data = Prefs.store.data(forKey: Self.backupKey),
              let saved = try? JSONDecoder().decode([Saved].self, from: data)
        else { return }
        for entry in saved {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == entry.display }) ?? (saved.count == 1 ? NSScreen.screens.first : nil) else { continue }
            var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
            if let scaling = entry.scaling { options[.imageScaling] = NSNumber(value: scaling) }
            if let clipping = entry.clipping { options[.allowClipping] = clipping }
            do {
                try NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: entry.path), for: screen, options: options)
                LockLog.write("wallpaper restored on display \(entry.display)")
            } catch {
                LockLog.write("wallpaper restore failed: \(error.localizedDescription)")
            }
        }
        Prefs.store.removeObject(forKey: Self.backupKey)
        appliedArtwork = nil
        image = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.removeOldFiles(keeping: nil) }
    }

    /// Called at launch: if Brim stopped while the artwork was up, put the wallpaper back.
    func recoverIfNeeded() {
        guard isApplied else { return }
        LockLog.write("recovering wallpaper left from a previous run")
        restore()
    }

    private func backUpIfNeeded() {
        guard !isApplied else { return }
        let saved: [Saved] = NSScreen.screens.compactMap { screen in
            guard let id = screen.displayID, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
            // Never back up one of Brim's own pictures as "the original".
            guard !url.path.hasPrefix(Self.folder.path) else { return nil }
            let options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
            return Saved(
                display: id,
                path: url.path,
                scaling: (options[.imageScaling] as? NSNumber)?.intValue,
                clipping: (options[.allowClipping] as? NSNumber)?.boolValue
            )
        }
        guard !saved.isEmpty, let data = try? JSONEncoder().encode(saved) else { return }
        Prefs.store.set(data, forKey: Self.backupKey)
        LockLog.write("backed up wallpaper: \(saved.map(\.path).joined(separator: ", "))")
    }

    private func removeOldFiles(keeping stamp: Int?) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil) else { return }
        for file in files where stamp == nil || !file.lastPathComponent.hasSuffix("-\(stamp!).jpg") {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// The artwork filling a screen: sharp (cropped to fill) or blurred, dimmed a little.
    static func compose(_ artwork: NSImage, for screen: NSScreen, style: LockWallpaperStyle, dim: Double) -> NSBitmapImageRep? {
        let scale = screen.backingScaleFactor
        let width = Int(screen.frame.width * scale)
        let height = Int(screen.frame.height * scale)
        guard var cgImage = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return nil }

        if style == .blurred, let blurred = blur(cgImage) {
            cgImage = blurred
        }
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        let source = CGSize(width: cgImage.width, height: cgImage.height)
        let fill = max(canvas.width / source.width, canvas.height / source.height)
        let drawn = CGSize(width: source.width * fill, height: source.height * fill)
        let rect = CGRect(x: (canvas.width - drawn.width) / 2, y: (canvas.height - drawn.height) / 2, width: drawn.width, height: drawn.height)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let cg = context.cgContext
        cg.interpolationQuality = .high
        cg.setFillColor(NSColor.black.cgColor)
        cg.fill(canvas)
        cg.draw(cgImage, in: rect)
        if dim > 0 {
            cg.setFillColor(NSColor.black.withAlphaComponent(min(0.8, dim)).cgColor)
            cg.fill(canvas)
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func blur(_ image: CGImage) -> CGImage? {
        let input = CIImage(cgImage: image)
        let radius = Double(max(image.width, image.height)) / 22
        guard let blur = CIFilter(name: "CIGaussianBlur"), let saturate = CIFilter(name: "CIColorControls") else { return nil }
        blur.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        blur.setValue(radius, forKey: kCIInputRadiusKey)
        saturate.setValue(blur.outputImage, forKey: kCIInputImageKey)
        saturate.setValue(1.3, forKey: kCIInputSaturationKey)
        guard let output = saturate.outputImage?.cropped(to: input.extent) else { return nil }
        return CIContext().createCGImage(output, from: input.extent)
    }
}
