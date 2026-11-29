import AudioToolbox
import CoreAudio
import Foundation
import Observation

/// Output volume and mute for the default output, and a microphone mute that holds for
/// every app. Notices volume changes made elsewhere (keyboard keys, Control Center) so
/// the notch can show a HUD.
///
/// Muting the microphone mutes every input device, not only the default one — apps like
/// Discord and Zoom often record from a device of their own choosing — using each
/// device's mute control and also zeroing its input volume. While muted, Brim watches
/// those controls and puts them back if an app turns the volume up again ("automatically
/// adjust microphone volume"), and mutes microphones plugged in later. The mute survives
/// Brim restarting; unmuting restores each device's own volume.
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
    /// Called when Brim mutes or unmutes the microphone.
    @ObservationIgnored var onInputMuteChange: ((Bool) -> Void)?

    @ObservationIgnored private var outputDevice = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var inputDevice = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var outputListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var systemListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var inputListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var suppressHUDUntil = Date.distantPast
    @ObservationIgnored private var started = false

    private static let inputMutedKey = "audio.inputMuted"
    private static let savedInputVolumesKey = "audio.savedInputVolumes"

    /// Whether Brim is holding the microphones muted.
    @ObservationIgnored private var holdsInputMute = Prefs.value(AudioService.inputMutedKey, false)

    func start() {
        guard !started else { return }
        started = true
        listenToSystem()
        bindOutputDevice()
        bindInputDevice()
        if holdsInputMute { applyInputMute() }
    }

    func stop() {
        for (address, block) in systemListeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        }
        systemListeners.removeAll()
        removeOutputListeners()
        removeInputListeners()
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

    func setInputMuted(_ muted: Bool) {
        holdsInputMute = muted
        Prefs.set(muted, Self.inputMutedKey)
        if muted {
            applyInputMute()
        } else {
            removeInputListeners()
            for device in Self.inputDevices() { unmute(device) }
        }
        isInputMuted = muted
        onInputMuteChange?(muted)
    }

    /// Mutes every input device and keeps watching them.
    private func applyInputMute() {
        removeInputListeners()
        for device in Self.inputDevices() {
            silence(device, rememberVolume: true)
            watchInput(device)
        }
        isInputMuted = true
    }

    /// Turns a device's mute on and its input volume down, on the main element and on
    /// each channel, whichever the device offers.
    private func silence(_ device: AudioObjectID, rememberVolume: Bool) {
        var saved = Self.savedInputVolumes()
        let uid = Self.deviceUID(device) ?? "\(device)"
        var volumes = saved[uid] ?? [:]
        for element in Self.inputElements(device) {
            var mute = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, element)
            if Self.isSettable(device, &mute), Self.getUInt32(device, &mute) != 1 {
                Self.setUInt32(device, &mute, 1)
            }
            var volume = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, element)
            if Self.isSettable(device, &volume), let current = Self.getFloat(device, &volume), current > 0 {
                if rememberVolume, volumes["\(element)"] == nil { volumes["\(element)"] = Double(current) }
                Self.setFloat(device, &volume, 0)
            }
        }
        if rememberVolume, !volumes.isEmpty {
            saved[uid] = volumes
            Prefs.set(saved, Self.savedInputVolumesKey)
        }
    }

    private func unmute(_ device: AudioObjectID) {
        var saved = Self.savedInputVolumes()
        let uid = Self.deviceUID(device) ?? "\(device)"
        let volumes = saved[uid] ?? [:]
        for element in Self.inputElements(device) {
            var mute = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, element)
            if Self.isSettable(device, &mute) { Self.setUInt32(device, &mute, 0) }
            var volume = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, element)
            if Self.isSettable(device, &volume), (Self.getFloat(device, &volume) ?? 1) == 0 {
                Self.setFloat(device, &volume, Float(max(0.1, volumes["\(element)"] ?? 0.75)))
            }
        }
        saved[uid] = nil
        Prefs.set(saved, Self.savedInputVolumesKey)
    }

    private static func isSilenced(_ device: AudioObjectID) -> Bool {
        var silenced = true
        for element in inputElements(device) {
            var mute = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, element)
            if isSettable(device, &mute), getUInt32(device, &mute) == 0 { silenced = false }
            var volume = address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, element)
            if isSettable(device, &volume), (getFloat(device, &volume) ?? 0) > 0 { silenced = false }
        }
        return silenced
    }

    /// Re-mutes a device if anything turns it back on while Brim holds the mute.
    private func watchInput(_ device: AudioObjectID) {
        for element in Self.inputElements(device) {
            for selector in [kAudioDevicePropertyMute, kAudioDevicePropertyVolumeScalar] {
                var address = Self.address(selector, kAudioDevicePropertyScopeInput, element)
                guard AudioObjectHasProperty(device, &address) else { continue }
                let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                    MainActor.assumeIsolated {
                        guard let self, self.holdsInputMute, !Self.isSilenced(device) else { return }
                        Log.app.info("Microphone \(device) was turned back on while muted; muting it again")
                        self.silence(device, rememberVolume: false)
                    }
                }
                if AudioObjectAddPropertyListenerBlock(device, &address, .main, block) == noErr {
                    inputListeners.append((device, address, block))
                }
            }
        }
    }

    private func removeInputListeners() {
        for (device, address, block) in inputListeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, block)
        }
        inputListeners.removeAll()
    }

    private static func savedInputVolumes() -> [String: [String: Double]] {
        (UserDefaults.standard.dictionary(forKey: savedInputVolumesKey) as? [String: [String: Double]]) ?? [:]
    }

    /// Every device that can record.
    private static func inputDevices() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { inputChannelCount($0) > 0 }
    }

    private static func inputChannelCount(_ device: AudioObjectID) -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    /// The main element, then one per channel.
    private static func inputElements(_ device: AudioObjectID) -> [AudioObjectPropertyElement] {
        [kAudioObjectPropertyElementMain] + (0..<min(inputChannelCount(device), 16)).map { AudioObjectPropertyElement($0 + 1) }
    }

    private static func deviceUID(_ device: AudioObjectID) -> String? {
        var address = address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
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
                    default:
                        self?.refreshOutputDevices()
                        // A microphone plugged in while muted starts muted too.
                        if self?.holdsInputMute == true { self?.applyInputMute() }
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
        if holdsInputMute {
            isInputMuted = true
            return
        }
        var muteAddress = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput)
        if AudioObjectHasProperty(inputDevice, &muteAddress), let muted = Self.getUInt32(inputDevice, &muteAddress), muted != 0 {
            isInputMuted = true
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
