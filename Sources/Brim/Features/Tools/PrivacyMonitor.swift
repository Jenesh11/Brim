import CoreAudio
import CoreMediaIO
import Foundation
import Observation

/// Knows when any app is using the camera or microphone. Camera Guard uses it to tell
/// you the moment a camera turns on; the notch shows a small indicator while it's on.
/// Listeners only exist while the guard is armed.
@MainActor
@Observable
final class PrivacyMonitor {
    private(set) var isCameraInUse = false
    private(set) var isMicrophoneInUse = false
    private(set) var isArmed = false

    /// Called when the camera or microphone starts (true) or stops (false) being used.
    @ObservationIgnored var onChange: ((_ camera: Bool, _ microphone: Bool) -> Void)?
    /// Brim's own camera mirror shouldn't trip the guard.
    @ObservationIgnored var ignoreCameraWhile: () -> Bool = { false }

    @ObservationIgnored private var cameraListeners: [(CMIOObjectID, CMIOObjectPropertyAddress, CMIOObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var micListener: (AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)?

    func setArmed(_ armed: Bool) {
        guard armed != isArmed else { return }
        isArmed = armed
        armed ? attach() : detach()
    }

    func toggle() { setArmed(!isArmed) }

    private func attach() {
        for device in Self.cameraDevices() {
            var address = Self.runningAddress
            let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                DispatchQueue.main.async { self?.refresh(notify: true) }
            }
            if CMIOObjectAddPropertyListenerBlock(device, &address, DispatchQueue.main, block) == noErr {
                cameraListeners.append((device, address, block))
            }
        }
        var micAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let input = Self.defaultInputDevice()
        let micBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh(notify: true) }
        }
        if AudioObjectAddPropertyListenerBlock(input, &micAddress, .main, micBlock) == noErr {
            micListener = (input, micAddress, micBlock)
        }
        refresh(notify: false)
    }

    private func detach() {
        for (device, address, block) in cameraListeners {
            var address = address
            CMIOObjectRemovePropertyListenerBlock(device, &address, DispatchQueue.main, block)
        }
        cameraListeners.removeAll()
        if let (device, address, block) = micListener {
            var address = address
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, block)
        }
        micListener = nil
        isCameraInUse = false
        isMicrophoneInUse = false
    }

    private func refresh(notify: Bool) {
        let camera = Self.cameraDevices().contains(where: Self.isRunning) && !ignoreCameraWhile()
        let microphone = Self.microphoneRunning()
        let changed = camera != isCameraInUse || microphone != isMicrophoneInUse
        let cameraStarted = camera && !isCameraInUse
        let micStarted = microphone && !isMicrophoneInUse
        isCameraInUse = camera
        isMicrophoneInUse = microphone
        if notify, changed, cameraStarted || micStarted {
            onChange?(cameraStarted, micStarted)
        }
    }

    // MARK: CoreMediaIO

    private static var runningAddress: CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    private static func cameraDevices() -> [CMIOObjectID] {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, &devices) == noErr else { return [] }
        return devices
    }

    private static func isRunning(_ device: CMIOObjectID) -> Bool {
        var address = runningAddress
        var running: UInt32 = 0
        var used: UInt32 = 0
        let status = CMIOObjectGetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running)
        return status == noErr && running != 0
    }

    // MARK: CoreAudio

    private static func defaultInputDevice() -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    private static func microphoneRunning() -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(defaultInputDevice(), &address, 0, nil, &size, &running)
        return status == noErr && running != 0
    }
}
