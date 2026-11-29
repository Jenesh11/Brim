#!/usr/bin/env swift
// Draws Brim's app icon and writes it as an .icns file (and, optionally, a PNG).
//   swift Scripts/make-icon.swift Resources/AppIcon.icns [docs/icon.png]
//
// The mark is a single capsule of glossy liquid — the notch's island, filled to the
// brim — on a deep graphite tile.
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"
let pngOutput = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    ).cgColor
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: locations)!
}

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let pixels = Int(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.interpolationQuality = .high
    let scale = size / 1024
    context.scaleBy(x: scale, y: scale)

    // Squircle tile with the standard macOS margins and drop shadow.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x000000, 0.4))
    context.addPath(tilePath)
    context.setFillColor(color(0x0B0B0F))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tilePath)
    context.clip()

    // Deep graphite, a touch lighter at the top.
    context.drawLinearGradient(
        gradient([color(0x26262E), color(0x121217), color(0x08080B)], [0, 0.55, 1]),
        start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: []
    )

    // Warm light spilling from the capsule.
    context.drawRadialGradient(
        gradient([color(0xFF6A88, 0.42), color(0x9B5CFF, 0.18), color(0x9B5CFF, 0)], [0, 0.45, 1]),
        startCenter: CGPoint(x: 512, y: 520), startRadius: 0,
        endCenter: CGPoint(x: 512, y: 520), endRadius: 470, options: []
    )

    // The capsule.
    let pill = CGRect(x: 512 - 290, y: 520 - 98, width: 580, height: 196)
    let pillPath = CGPath(roundedRect: pill, cornerWidth: 98, cornerHeight: 98, transform: nil)

    // Coloured glow under it.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -26), blur: 70, color: color(0xFF4F7B, 0.65))
    context.addPath(pillPath)
    context.setFillColor(color(0xFF7A6B))
    context.fillPath()
    context.restoreGState()

    // Liquid: amber → coral → magenta → violet.
    context.saveGState()
    context.addPath(pillPath)
    context.clip()
    context.drawLinearGradient(
        gradient([color(0xFFC24B), color(0xFF7A59), color(0xFF4F8B), color(0xA35BFF)], [0, 0.32, 0.64, 1]),
        start: CGPoint(x: pill.minX, y: pill.midY), end: CGPoint(x: pill.maxX, y: pill.midY), options: []
    )
    // Depth: darker towards the bottom.
    context.drawLinearGradient(
        gradient([color(0x000000, 0), color(0x2A0030, 0.32)], [0.45, 1]),
        start: CGPoint(x: 512, y: pill.maxY), end: CGPoint(x: 512, y: pill.minY), options: []
    )
    // Glossy highlight across the top half.
    let gloss = CGRect(x: pill.minX + 30, y: pill.midY + 6, width: pill.width - 60, height: pill.height / 2 - 18)
    context.addPath(CGPath(roundedRect: gloss, cornerWidth: gloss.height / 2, cornerHeight: gloss.height / 2, transform: nil))
    context.clip()
    context.drawLinearGradient(
        gradient([color(0xFFFFFF, 0.62), color(0xFFFFFF, 0.06)], [0, 1]),
        start: CGPoint(x: 512, y: gloss.maxY), end: CGPoint(x: 512, y: gloss.minY), options: []
    )
    context.restoreGState()

    // The brim: a bright rim of light around the capsule.
    context.saveGState()
    context.addPath(pillPath)
    context.setLineWidth(4)
    context.setStrokeColor(color(0xFFFFFF, 0.38))
    context.strokePath()
    context.restoreGState()

    // A small specular glint.
    context.saveGState()
    let glint = CGRect(x: pill.minX + 70, y: pill.maxY - 58, width: 74, height: 26)
    context.addEllipse(in: glint)
    context.setFillColor(color(0xFFFFFF, 0.55))
    context.setShadow(offset: .zero, blur: 14, color: color(0xFFFFFF, 0.6))
    context.fillPath()
    context.restoreGState()

    // Glass edge along the top of the tile.
    context.addPath(tilePath)
    context.setLineWidth(5)
    context.setStrokeColor(color(0xFFFFFF, 0.09))
    context.strokePath()

    context.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Brim-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let rep = drawIcon(size: CGFloat(base * multiplier))
        let name = multiplier == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
if let pngOutput {
    try drawIcon(size: 512).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: pngOutput))
    print("✓ \(pngOutput)")
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output]
try process.run()
process.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
guard process.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed\n".data(using: .utf8)!)
    exit(1)
}
print("✓ \(output)")
