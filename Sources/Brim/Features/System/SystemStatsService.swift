import BrimCore
import Darwin
import Foundation
import IOKit
import Observation

/// Live CPU, temperature, GPU, memory, disk and network readings, plus the busiest
/// processes. Sampling only runs while some view has asked for it (`beginSampling`), so
/// stats cost nothing while hidden.
@MainActor
@Observable
final class SystemStatsService {
    enum ProcessSort: String, CaseIterable, Identifiable {
        case cpu
        case memory
        var id: String { rawValue }
        var title: String { self == .cpu ? "CPU" : "Memory" }
    }

    private(set) var cpu = SampleHistory(capacity: 40)
    private(set) var cpuTemperature: Double?
    private(set) var gpu: Double?
    private(set) var memoryUsed: UInt64 = 0
    private(set) var memoryTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    private(set) var downloadRate: Double = 0
    private(set) var uploadRate: Double = 0
    private(set) var download = SampleHistory(capacity: 40)
    private(set) var thermalState = ProcessInfo.processInfo.thermalState
    private(set) var volumes: [VolumeUsage] = []
    private(set) var processes: [ProcessSampler.Usage] = []
    var processSort: ProcessSort = .cpu {
        didSet { sortProcesses() }
    }

    @ObservationIgnored private var demand = 0
    @ObservationIgnored private var processDemand = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastTicks: [CPUTicks] = []
    @ObservationIgnored private var lastNetwork: (rx: UInt64, tx: UInt64, at: Date)?
    @ObservationIgnored private var lastVolumeCheck = Date.distantPast
    @ObservationIgnored private lazy var sensors = TemperatureSensors()
    @ObservationIgnored private let processSampler = ProcessSampler()
    @ObservationIgnored private var rawProcesses: [ProcessSampler.Usage] = []

    var memoryFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }
    var cpuUsage: Double { cpu.latest ?? 0 }
    var bootVolume: VolumeUsage? { volumes.first { $0.id == "/" } ?? volumes.first }

    func beginSampling(processes wantsProcesses: Bool = false) {
        demand += 1
        if wantsProcesses { processDemand += 1 }
        guard timer == nil else {
            if wantsProcesses { sampleProcesses() }
            return
        }
        sample()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func endSampling(processes wantsProcesses: Bool = false) {
        demand = max(0, demand - 1)
        if wantsProcesses { processDemand = max(0, processDemand - 1) }
        guard demand == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        let ticks = Self.cpuTicks()
        if !lastTicks.isEmpty {
            cpu.append(SystemMath.cpuUsage(previous: lastTicks, current: ticks))
        }
        lastTicks = ticks

        let memory = Self.memory()
        memoryUsed = memory.used
        memoryTotal = memory.total

        let now = Date()
        let network = Self.networkBytes()
        if let last = lastNetwork {
            let interval = now.timeIntervalSince(last.at)
            downloadRate = SystemMath.rate(previous: last.rx, current: network.rx, interval: interval)
            uploadRate = SystemMath.rate(previous: last.tx, current: network.tx, interval: interval)
            download.append(downloadRate)
        }
        lastNetwork = (network.rx, network.tx, now)

        gpu = Self.gpuUtilization()
        cpuTemperature = sensors.cpuTemperature()
        thermalState = ProcessInfo.processInfo.thermalState
        refreshVolumesIfStale(now)
        if processDemand > 0 { sampleProcesses() }
    }

    private func sampleProcesses() {
        rawProcesses = processSampler.sample()
        sortProcesses()
    }

    private func sortProcesses() {
        let sorted: [ProcessSampler.Usage]
        switch processSort {
        case .cpu: sorted = rawProcesses.sorted { $0.cpu > $1.cpu }
        case .memory: sorted = rawProcesses.sorted { $0.memory > $1.memory }
        }
        processes = Array(sorted.prefix(5))
    }

    /// Volume queries take tens of milliseconds, so they run at most every 30 seconds
    /// and off the main thread.
    private func refreshVolumesIfStale(_ now: Date) {
        guard now.timeIntervalSince(lastVolumeCheck) > 30 else { return }
        lastVolumeCheck = now
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let volumes = VolumeUsage.mounted()
            DispatchQueue.main.async { self?.volumes = volumes }
        }
    }

    // MARK: Kernel readers

    private static func cpuTicks() -> [CPUTicks] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info
        else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(cpuCount)).map { core in
            let base = Int(CPU_STATE_MAX) * core
            func value(_ state: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[base + Int(state)])) }
            return CPUTicks(user: value(CPU_STATE_USER), system: value(CPU_STATE_SYSTEM), idle: value(CPU_STATE_IDLE), nice: value(CPU_STATE_NICE))
        }
    }

    /// Memory in use the way Activity Monitor counts it: app memory + wired + compressed.
    private static func memory() -> (used: UInt64, total: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = UInt64(getpagesize())
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = internalPages > purgeable ? internalPages - purgeable : 0
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        return (min(used, total), total)
    }

    /// Total bytes received and sent on non-loopback interfaces, using 64-bit counters.
    private static func networkBytes() -> (rx: UInt64, tx: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return (0, 0) }

        var rx: UInt64 = 0
        var tx: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if message.ifm_flags & IFF_LOOPBACK == 0 {
                        rx &+= message.ifm_data.ifi_ibytes
                        tx &+= message.ifm_data.ifi_obytes
                    }
                }
                offset += messageLength
            }
        }
        return (rx, tx)
    }

    /// GPU busy share from the accelerator's performance statistics.
    private static func gpuUtilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let property = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
               let stats = property as? [String: Any],
               let utilization = (stats["Device Utilization %"] as? Int) ?? (stats["GPU Activity(%)"] as? Int) {
                best = max(best ?? 0, Double(utilization) / 100)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return best
    }
}

extension ProcessInfo.ThermalState {
    var label: String {
        switch self {
        case .nominal: "Normal"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }
}
