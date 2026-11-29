import Foundation

/// Cumulative CPU tick counters for one core, as reported by the kernel.
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    public var busy: UInt64 { user &+ system &+ nice }
    public var total: UInt64 { busy &+ idle }
}

public enum SystemMath {
    /// Share of CPU time spent busy between two samples, across all cores, from 0 to 1.
    public static func cpuUsage(previous: [CPUTicks], current: [CPUTicks]) -> Double {
        guard previous.count == current.count, !current.isEmpty else { return 0 }
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for (old, new) in zip(previous, current) where new.total >= old.total && new.busy >= old.busy {
            busy += new.busy - old.busy
            total += new.total - old.total
        }
        guard total > 0 else { return 0 }
        return min(1, Double(busy) / Double(total))
    }

    /// Per-second rate between two cumulative counter readings. Counter resets read as zero.
    public static func rate(previous: UInt64, current: UInt64, interval: TimeInterval) -> Double {
        guard interval > 0, current >= previous else { return 0 }
        return Double(current - previous) / interval
    }
}

/// A fixed-capacity history, oldest first, for sparklines.
public struct SampleHistory: Equatable, Sendable {
    public private(set) var values: [Double] = []
    public let capacity: Int

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    public mutating func append(_ value: Double) {
        values.append(value)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }

    public var latest: Double? { values.last }
    public var peak: Double { values.max() ?? 0 }
}
