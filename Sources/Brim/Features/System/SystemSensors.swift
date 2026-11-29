import AppKit
import Darwin
import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration

/// Die temperatures from the HID thermal sensors Apple silicon exposes. The HID event
/// system client is private API, looked up at runtime; if it's missing, temperatures are
/// simply unavailable.
final class TemperatureSensors {
    private typealias ClientCreate = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias SetMatching = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (UnsafeRawPointer, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEvent = @convention(c) (UnsafeRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias GetFloat = @convention(c) (UnsafeMutableRawPointer, Int32) -> Double

    private let copyServices: CopyServices?
    private let copyProperty: CopyProperty?
    private let copyEvent: CopyEvent?
    private let getFloat: GetFloat?
    private let client: UnsafeMutableRawPointer?

    private static let temperatureEventType: Int64 = 15

    init() {
        let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
        func load<T>(_ name: String, _ type: T.Type) -> T? {
            guard let handle, let symbol = dlsym(handle, name) else { return nil }
            return unsafeBitCast(symbol, to: type)
        }
        let create = load("IOHIDEventSystemClientCreate", ClientCreate.self)
        let setMatching = load("IOHIDEventSystemClientSetMatching", SetMatching.self)
        copyServices = load("IOHIDEventSystemClientCopyServices", CopyServices.self)
        copyProperty = load("IOHIDServiceClientCopyProperty", CopyProperty.self)
        copyEvent = load("IOHIDServiceClientCopyEvent", CopyEvent.self)
        getFloat = load("IOHIDEventGetFloatValue", GetFloat.self)

        if let create, let setMatching, let client = create(kCFAllocatorDefault) {
            // Apple vendor usage page, temperature sensor usage.
            let matching = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary
            _ = setMatching(client, matching)
            self.client = client
        } else {
            client = nil
        }
    }

    deinit {
        if let client { Unmanaged<AnyObject>.fromOpaque(client).release() }
    }

    /// Average CPU die temperature in °C, or nil when the sensors can't be read.
    func cpuTemperature() -> Double? {
        let readings = readAll()
        let cpu = readings.filter { name, _ in
            name.contains("tdie") || name.contains("cpu") || name.contains("pacc") || name.contains("eacc")
        }
        let chosen = cpu.isEmpty ? readings.filter { !$0.name.contains("battery") && !$0.name.contains("gas gauge") } : cpu
        return Self.average(chosen.map(\.value))
    }

    /// Battery pack temperature in °C from the gas gauge sensor, or nil.
    func batteryTemperature() -> Double? {
        Self.average(readAll().filter { $0.name.contains("gas gauge") || $0.name.contains("battery") }.map(\.value))
    }

    private static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// Every temperature sensor as (lowercased product name, °C).
    private func readAll() -> [(name: String, value: Double)] {
        guard let client, let copyServices, let copyProperty, let copyEvent, let getFloat,
              let services = copyServices(client)?.takeRetainedValue()
        else { return [] }
        var readings: [(name: String, value: Double)] = []
        let field = Int32(Self.temperatureEventType << 16)
        for index in 0..<CFArrayGetCount(services) {
            guard let service = CFArrayGetValueAtIndex(services, index) else { continue }
            let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String ?? ""
            guard let event = copyEvent(service, Self.temperatureEventType, 0, 0) else { continue }
            let value = getFloat(event, field)
            Unmanaged<AnyObject>.fromOpaque(event).release()
            guard value > 0, value < 130 else { continue }
            readings.append((name.lowercased(), value))
        }
        return readings
    }
}

/// CPU share and memory of running processes, from libproc. Only processes the user
/// owns can be read, which is everything worth showing.
final class ProcessSampler {
    struct Usage: Identifiable, Equatable {
        let id: pid_t
        let name: String
        let cpu: Double
        let memory: UInt64
    }

    private var lastTimes: [pid_t: UInt64] = [:]
    private var lastSample: UInt64 = 0
    private let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(1, info.denom)))
    }()

    func sample() -> [Usage] {
        let now = mach_absolute_time()
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        guard capacity > 64 else { return [] }
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
        guard count > 0 else { return [] }

        let elapsed = lastSample == 0 ? 0 : Double((now - lastSample) * timebase.numer / timebase.denom)
        var times: [pid_t: UInt64] = [:]
        var usages: [Usage] = []
        let infoSize = Int32(MemoryLayout<proc_taskinfo>.stride)

        for pid in pids.prefix(count) where pid > 0 {
            var info = proc_taskinfo()
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, infoSize) == infoSize else { continue }
            let cpuTime = (info.pti_total_user + info.pti_total_system) * timebase.numer / timebase.denom
            times[pid] = cpuTime
            var share = 0.0
            if elapsed > 0, let previous = lastTimes[pid], cpuTime >= previous {
                share = Double(cpuTime - previous) / elapsed
            }
            usages.append(Usage(id: pid, name: Self.name(of: pid), cpu: share, memory: info.pti_resident_size))
        }
        lastTimes = times
        lastSample = now
        return usages
    }

    private static func name(of pid: pid_t) -> String {
        if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName {
            return name
        }
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buffer, UInt32(buffer.count))
        let name = String(cString: buffer)
        return name.isEmpty ? "pid \(pid)" : name
    }
}

/// A mounted volume and its space.
struct VolumeUsage: Identifiable, Equatable {
    let id: String
    let name: String
    let free: Int64
    let total: Int64

    var usedFraction: Double { total > 0 ? Double(total - free) / Double(total) : 0 }

    static func mounted() -> [VolumeUsage] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.volumeIsBrowsable != false,
                  let total = values.volumeTotalCapacity, total > 0
            else { return nil }
            let free = values.volumeAvailableCapacityForImportantUsage ?? Int64(values.volumeAvailableCapacity ?? 0)
            return VolumeUsage(id: url.path, name: values.volumeName ?? url.lastPathComponent, free: free, total: Int64(total))
        }
    }
}

/// Health details from the battery controller, read on demand.
struct BatteryDetails: Equatable {
    var deviceName: String
    var healthPercent: Int?
    var cycleCount: Int?
    var temperature: Double?
    var adapterWatts: Int?

    static func read() -> BatteryDetails {
        let name = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "This Mac"
        var details = BatteryDetails(deviceName: name)
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            let batteryData = property("BatteryData") as? [String: Any] ?? [:]
            func value(_ key: String) -> Int? {
                (property(key) as? Int) ?? (batteryData[key] as? Int)
            }
            // Apple silicon reports health as a percentage, the figure System Settings shows.
            if let percent = property("MaxCapacity") as? Int, (1...100).contains(percent) {
                details.healthPercent = percent
            } else if let design = value("DesignCapacity"), design > 0,
                      let maximum = value("AppleRawMaxCapacity") ?? value("NominalChargeCapacity") {
                details.healthPercent = min(100, Int((Double(maximum) / Double(design) * 100).rounded()))
            }
            details.cycleCount = value("CycleCount")
            if let raw = value("Temperature") ?? value("VirtualTemperature") { details.temperature = Double(raw) / 100 }
        }
        if details.temperature == nil { details.temperature = TemperatureSensors().batteryTemperature() }
        if let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
            details.adapterWatts = adapter[kIOPSPowerAdapterWattsKey] as? Int
        }
        return details
    }
}
