import AudioToolbox
import CoreAudio
import Foundation
import Observation

/// Output volume and mute, and microphone mute, for the default devices. Notices volume
/// changes made elsewhere (keyboard keys, Control Center) so the notch can show a HUD.
@MainActor
@Observable
final class AudioService {
    private(set) var volume: Float = 0
    private(set) var isOutputMuted = false
    private(set) var isInputMuted = false
    private(set) var outputDeviceName = ""
    private(set) var outputDevices: [OutputDevice] = []

    struct OutputDevice: Identifiable, Equatable {
        let id: AudioObjectID
        let name: String
        let transport: UInt32
        let isDefault: Bool

        var symbol: String {
            let lower = name.lowercased()
            if lower.contains("airpods max") { return "airpodsmax" }
            if lower.contains("airpods pro") { return "airpodspro" }
            if lower.contains("airpods") { return "airpods" }
            switch transport {
            case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
            case kAudioDeviceTransportTypeUSB: return "hifispeaker"
            case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "waveform"
            case kAudioDeviceTransportTypeBuiltIn: return lower.contains("headphone") ? "headphones" : "laptopcomputer"
            default: return "speaker.wave.2"
            }
        }
    }

    /// Called when the volume or mute changes from outside Brim.
    @ObservationIgnored var onExternalChange: ((Float, Bool) -> Void)?

    @ObservationIgnored private var outputDevice = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var inputDevice = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var outputListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var systemListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var suppressHUDUntil = Date.distantPast
    @ObservationIgnored private var started = false

    private static let savedInputVolumeKey = "audio.savedInputVolume"

    func start() {
        guard !started else { return }
        started = true
        listenToSystem()
        bindOutputDevice()
        bindInputDevice()
    }

    func stop() {
        for (address, block) in systemListeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        }
        systemListeners.removeAll()
        removeOutputListeners()
        started = false
    }

    // MARK: Output

    func setVolume(_ value: Float) {
        let clamped = min(1, max(0, value))
        suppressHUDUntil = Date().addingTimeInterval(0.6)
        if Self.setFloat(outputDevice, Self.volumeAddress, clamped) == false {
            for channel in [UInt32(1), UInt32(2)] {
                var address = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, channel)
                _ = Self.setFloat(outputDevice, &address, clamped)
            }
        }
        if isOutputMuted && clamped > 0 { setOutputMuted(false) }
        volume = clamped
    }

    func setOutputMuted(_ muted: Bool) {
        suppressHUDUntil = Date().addingTimeInterval(0.6)
        var address = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        _ = Self.setUInt32(outputDevice, &address, muted ? 1 : 0)
        isOutputMuted = muted
    }

    func toggleOutputMute() { setOutputMuted(!isOutputMuted) }

    /// Makes a device the system's sound output.
    func selectOutput(_ device: OutputDevice) {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var id = device.id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
    }

    func refreshOutputDevices() {
        var address = Self.address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return }
        outputDevices = ids.compactMap { id in
            var streams = Self.address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0,
                  let name = Self.deviceName(id)
            else { return nil }
            var transportAddress = Self.address(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)
            let transport = Self.getUInt32(id, &transportAddress) ?? 0
            return OutputDevice(id: id, name: name, transport: transport, isDefault: id == outputDevice)
        }
    }

    // MARK: Input

    func toggleInputMute() { setInputMuted(!isInputMuted) }

    /// Mutes the microphone with the device's mute control, or by zeroing its input
    /// volume when the device has none (as with many built-in microphones).
    func setInputMuted(_ muted: Bool) {
        var muteAddress = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput)
        if Self.isSettable(inputDevice, &muteAddress) {
            _ = Self.setUInt32(inputDevice, &muteAddress, muted ? 1 : 0)
        } else {
            var volumeAddress = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput)
            if muted {
                let current = Self.getFloat(inputDevice, &volumeAddress) ?? 0.75
                if current > 0 { UserDefaults.standard.set(current, forKey: Self.savedInputVolumeKey) }
                _ = Self.setFloat(inputDevice, &volumeAddress, 0)
            } else {
                let saved = UserDefaults.standard.object(forKey: Self.savedInputVolumeKey) as? Float ?? 0.75
                _ = Self.setFloat(inputDevice, &volumeAddress, max(0.1, saved))
            }
        }
        isInputMuted = muted
    }

    // MARK: Device binding

    private func listenToSystem() {
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
            var address = Self.address(selector, kAudioObjectPropertyScopeGlobal)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated {
                    switch selector {
                    case kAudioHardwarePropertyDefaultOutputDevice: self?.bindOutputDevice()
                    case kAudioHardwarePropertyDefaultInputDevice: self?.bindInputDevice()
                    default: self?.refreshOutputDevices()
                    }
                }
            }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block) == noErr {
                systemListeners.append((address, block))
            }
        }
    }

    private func bindOutputDevice() {
        removeOutputListeners()
        outputDevice = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        outputDeviceName = Self.deviceName(outputDevice) ?? ""
        refreshOutput(notify: false)
        refreshOutputDevices()

        let selectors: [(AudioObjectPropertySelector, AudioObjectPropertyElement)] = [
            (kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyMute, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyVolumeScalar, 1),
        ]
        for (selector, element) in selectors {
            var address = Self.address(selector, kAudioDevicePropertyScopeOutput, element)
            guard AudioObjectHasProperty(outputDevice, &address) else { continue }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refreshOutput(notify: true) }
            }
            if AudioObjectAddPropertyListenerBlock(outputDevice, &address, .main, block) == noErr {
                outputListeners.append((address, block))
            }
        }
    }

    private func removeOutputListeners() {
        for (address, block) in outputListeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(outputDevice, &address, .main, block)
        }
        outputListeners.removeAll()
    }

    private func bindInputDevice() {
        inputDevice = Self.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        var muteAddress = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput)
        if AudioObjectHasProperty(inputDevice, &muteAddress), let muted = Self.getUInt32(inputDevice, &muteAddress) {
            isInputMuted = muted != 0
        } else {
            var volumeAddress = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput)
            isInputMuted = (Self.getFloat(inputDevice, &volumeAddress) ?? 1) == 0
        }
    }

    private func refreshOutput(notify: Bool) {
        var volumeAddress = Self.volumeAddress
        var newVolume = Self.getFloat(outputDevice, &volumeAddress)
        if newVolume == nil {
            var channel = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, 1)
            newVolume = Self.getFloat(outputDevice, &channel)
        }
        var muteAddress = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        let newMuted = (Self.getUInt32(outputDevice, &muteAddress) ?? 0) != 0
        let resolvedVolume = newVolume ?? volume
        let changed = abs(resolvedVolume - volume) > 0.001 || newMuted != isOutputMuted
        volume = resolvedVolume
        isOutputMuted = newMuted
        if notify, changed, Date() > suppressHUDUntil {
            onExternalChange?(resolvedVolume, newMuted)
        }
    }

    // MARK: CoreAudio helpers

    private static var volumeAddress: AudioObjectPropertyAddress {
        address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
    }

    private static func address(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope,
        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID {
        var address = address(selector, kAudioObjectPropertyScopeGlobal)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    private static func deviceName(_ device: AudioObjectID) -> String? {
        var address = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }

    private static func isSettable(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        guard device != kAudioObjectUnknown, AudioObjectHasProperty(device, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func getFloat(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> Float? {
        guard device != kAudioObjectUnknown, AudioObjectHasProperty(device, &address) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    @discardableResult
    private static func setFloat(_ device: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: Float) -> Bool {
        var address = address
        return setFloat(device, &address, value)
    }

    @discardableResult
    private static func setFloat(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress, _ value: Float) -> Bool {
        guard isSettable(device, &address) else { return false }
        var value = Float32(value)
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    private static func getUInt32(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> UInt32? {
        guard device != kAudioObjectUnknown, AudioObjectHasProperty(device, &address) else { return nil }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    @discardableResult
    private static func setUInt32(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress, _ value: UInt32) -> Bool {
        guard isSettable(device, &address) else { return false }
        var value = value
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }
}
