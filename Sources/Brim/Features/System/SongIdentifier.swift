import AVFoundation
import Observation
import ShazamKit

/// Identifies music playing nearby with ShazamKit. The microphone is used only while a
/// request is in flight.
@MainActor
@Observable
final class SongIdentifier {
    enum State: Equatable {
        case idle
        case listening
        case matched(title: String, artist: String, appleMusicURL: URL?)
        case noMatch
        case failed(String)
    }

    private(set) var state: State = .idle
    @ObservationIgnored var onResult: ((State) -> Void)?
    @ObservationIgnored private var session: SHManagedSession?
    @ObservationIgnored private var task: Task<Void, Never>?

    var isListening: Bool { state == .listening }

    func toggle() {
        isListening ? cancel() : identify()
    }

    func identify() {
        guard !isListening else { return }
        task = Task { [weak self] in
            guard let self else { return }
            guard await Self.microphoneAllowed() else {
                finish(.failed("Allow microphone access in System Settings › Privacy & Security."))
                return
            }
            let session = SHManagedSession()
            self.session = session
            state = .listening
            onResult?(.listening)

            let timeout = Task {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                session.cancel()
            }
            let result = await session.result()
            timeout.cancel()
            switch result {
            case .match(let match):
                let item = match.mediaItems.first
                finish(.matched(title: item?.title ?? "Unknown song", artist: item?.artist ?? "", appleMusicURL: item?.appleMusicURL))
            case .noMatch:
                finish(.noMatch)
            case .error(let error, _):
                finish(.failed(error.localizedDescription))
            }
        }
    }

    func cancel() {
        session?.cancel()
        task?.cancel()
        finish(.idle)
    }

    private func finish(_ newState: State) {
        session = nil
        state = newState
        onResult?(newState)
        guard newState != .idle else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if self?.state == newState { self?.state = .idle }
        }
    }

    private static func microphoneAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }
}
