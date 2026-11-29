@preconcurrency import AVFoundation
import SwiftUI

/// A mirrored live camera preview. The camera runs only while the view is on screen and
/// the user has started it.
@MainActor
final class CameraMirror {
    /// True while Brim's own mirror holds the camera, so Camera Guard can ignore it.
    static private(set) var isActive = false

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "dev.brim.camera-mirror")
    private var configured = false

    func start() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        default:
            return false
        }
        if !configured {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input)
            else { return false }
            session.beginConfiguration()
            session.sessionPreset = .medium
            session.addInput(input)
            session.commitConfiguration()
            configured = true
        }
        Self.isActive = true
        let session = session
        queue.async { session.startRunning() }
        return true
    }

    func stop() {
        Self.isActive = false
        let session = session
        queue.async { session.stopRunning() }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
