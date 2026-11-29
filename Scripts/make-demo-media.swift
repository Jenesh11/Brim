// Turns the raw demo recording into README media, with Apple's frameworks only.
//
//   swiftc -O Scripts/make-demo-media.swift -o /tmp/demo-media
//   /tmp/demo-media video  raw.mov music.wav out.mp4         # 1280×720 H.264 with the music
//   /tmp/demo-media compact out.mp4 small.mp4 kbps             # re-encode at a set video bitrate
//   /tmp/demo-media stills out.mp4 folder [crop=x,y,w,h] t1 t2 … # PNG frames at those seconds
//   /tmp/demo-media gif    out.mp4 out.gif width fps [crop=x,y,w,h] a-b c-d …  # GIF from time ranges
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else { fail("usage: demo-media video|stills|gif …") }

func makeVideo(raw: URL, music: URL, output: URL) async throws {
    let video = AVURLAsset(url: raw)
    let audio = AVURLAsset(url: music)
    let composition = AVMutableComposition()
    guard let sourceVideo = try await video.loadTracks(withMediaType: .video).first else { fail("no video track") }
    let length = try await video.load(.duration)

    let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
    try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: sourceVideo, at: .zero)
    videoTrack.preferredTransform = try await sourceVideo.load(.preferredTransform)

    let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
    if let sourceAudio = try await audio.loadTracks(withMediaType: .audio).first {
        let musicLength = try await audio.load(.duration)
        try audioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(length, musicLength)), of: sourceAudio, at: .zero)
    }

    // Fade the music out over the last three seconds of the picture.
    let mix = AVMutableAudioMix()
    let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
    let fadeStart = CMTimeSubtract(length, CMTime(seconds: 3, preferredTimescale: 600))
    parameters.setVolume(0.9, at: .zero)
    parameters.setVolumeRamp(fromStartVolume: 0.9, toEndVolume: 0, timeRange: CMTimeRange(start: fadeStart, duration: CMTime(seconds: 3, preferredTimescale: 600)))
    mix.inputParameters = [parameters]

    try? FileManager.default.removeItem(at: output)
    guard let export = AVAssetExportSession(asset: composition, presetName: ProcessInfo.processInfo.environment["DEMO_PRESET"] ?? AVAssetExportPreset1280x720) else { fail("no export session") }
    export.audioMix = mix
    export.shouldOptimizeForNetworkUse = true
    try await export.export(to: output, as: .mp4)
    print("✓ \(output.path) — \(Int(length.seconds))s")
}

/// Re-encodes a finished video at a fixed H.264 bitrate (for size-capped uploads).
func compact(_ input: URL, to output: URL, kbps: Int) async throws {
    let asset = AVURLAsset(url: input)
    guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { fail("no video") }
    let audioTrack = try await asset.loadTracks(withMediaType: .audio).first
    let size = try await videoTrack.load(.naturalSize)

    let reader = try AVAssetReader(asset: asset)
    let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(videoOutput)
    var audioOutput: AVAssetReaderTrackOutput?
    if let audioTrack {
        let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        reader.add(output)
        audioOutput = output
    }

    try? FileManager.default.removeItem(at: output)
    let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(size.width),
        AVVideoHeightKey: Int(size.height),
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: kbps * 1000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalKey: 240,
        ],
    ])
    videoInput.expectsMediaDataInRealTime = false
    writer.add(videoInput)
    var audioInput: AVAssetWriterInput?
    if audioOutput != nil {
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 128_000,
        ])
        writer.add(input)
        audioInput = input
    }

    reader.startReading()
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    let group = DispatchGroup()
    func pump(_ input: AVAssetWriterInput, _ output: AVAssetReaderTrackOutput, _ label: String) {
        group.enter()
        let queue = DispatchQueue(label: label)
        input.requestMediaDataWhenReady(on: queue) {
            while input.isReadyForMoreMediaData {
                guard let buffer = output.copyNextSampleBuffer() else {
                    input.markAsFinished()
                    group.leave()
                    return
                }
                input.append(buffer)
            }
        }
    }
    pump(videoInput, videoOutput, "video")
    if let audioInput, let audioOutput { pump(audioInput, audioOutput, "audio") }
    await withCheckedContinuation { continuation in group.notify(queue: .global()) { continuation.resume() } }
    await writer.finishWriting()
    guard writer.status == .completed else { fail("compact failed: \(String(describing: writer.error))") }
    print("✓ \(output.path)")
}

func writePNG(_ image: CGImage, to url: URL, width: Int? = nil) {
    var image = image
    if let width, image.width > width {
        let height = Int(Double(image.height) * Double(width) / Double(image.width))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        image = context.makeImage()!
    }
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

func generator(for url: URL) -> AVAssetImageGenerator {
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    return generator
}

func stills(from video: URL, into folder: URL, crop: CGRect?, times: [Double]) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let generator = generator(for: video)
    for time in times {
        var (image, _) = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600))
        if let crop, let cropped = image.cropping(to: crop) { image = cropped }
        let url = folder.appendingPathComponent(String(format: "frame-%05.1f.png", time))
        writePNG(image, to: url)
        print("✓ \(url.lastPathComponent)")
    }
}

func scaled(_ image: CGImage, width: Int) -> CGImage {
    let height = Int(Double(image.height) * Double(width) / Double(image.width))
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

func gif(from video: URL, to output: URL, width: Int, fps: Double, crop: CGRect?, ranges: [(Double, Double)]) async throws {
    let generator = generator(for: video)
    var frames: [CGImage] = []
    for (start, end) in ranges {
        var time = start
        while time < end {
            var (image, _) = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600))
            if let crop, let cropped = image.cropping(to: crop) { image = cropped }
            frames.append(scaled(image, width: width))
            time += 1 / fps
        }
    }
    try? FileManager.default.removeItem(at: output)
    guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { fail("no gif destination") }
    CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    let frameProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
    for frame in frames { CGImageDestinationAddImage(destination, frame, frameProperties) }
    guard CGImageDestinationFinalize(destination) else { fail("gif failed") }
    print("✓ \(output.path) — \(frames.count) frames")
}

let semaphore = DispatchSemaphore(value: 0)
Task {
    do {
        switch arguments[1] {
        case "video":
            try await makeVideo(raw: URL(fileURLWithPath: arguments[2]), music: URL(fileURLWithPath: arguments[3]), output: URL(fileURLWithPath: arguments[4]))
        case "compact":
            try await compact(URL(fileURLWithPath: arguments[2]), to: URL(fileURLWithPath: arguments[3]), kbps: Int(arguments[4]) ?? 800)
        case "stills":
            let crop = arguments.first { $0.hasPrefix("crop=") }.map { value -> CGRect in
                let n = value.dropFirst(5).split(separator: ",").compactMap { Double($0) }
                return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
            }
            try await stills(from: URL(fileURLWithPath: arguments[2]), into: URL(fileURLWithPath: arguments[3]), crop: crop, times: arguments.dropFirst(4).compactMap(Double.init))
        case "gif":
            let crop = arguments.first { $0.hasPrefix("crop=") }.map { value -> CGRect in
                let n = value.dropFirst(5).split(separator: ",").compactMap { Double($0) }
                return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
            }
            let ranges = arguments.dropFirst(6).filter { !$0.hasPrefix("crop=") }.compactMap { range -> (Double, Double)? in
                let parts = range.split(separator: "-").compactMap { Double($0) }
                return parts.count == 2 ? (parts[0], parts[1]) : nil
            }
            try await gif(from: URL(fileURLWithPath: arguments[2]), to: URL(fileURLWithPath: arguments[3]), width: Int(arguments[4]) ?? 720, fps: Double(arguments[5]) ?? 10, crop: crop, ranges: ranges)
        default:
            fail("unknown command \(arguments[1])")
        }
    } catch {
        fail("error: \(error)")
    }
    semaphore.signal()
}
semaphore.wait()
