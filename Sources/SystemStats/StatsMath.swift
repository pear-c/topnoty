import Foundation

public struct CPUUsage: Sendable, Equatable {
    public var user: Double
    public var system: Double

    public init(user: Double, system: Double) {
        self.user = user
        self.system = system
    }

    public var total: Double { user + system }
}

public struct MemoryUsage: Sendable, Equatable {
    public var usedBytes: UInt64
    public var totalBytes: UInt64

    public init(usedBytes: UInt64, totalBytes: UInt64) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
    }

    public var percent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, Double(usedBytes) / Double(totalBytes) * 100)
    }
}

public struct NetworkRate: Sendable, Equatable {
    public var downBytesPerSecond: Double
    public var upBytesPerSecond: Double

    public init(downBytesPerSecond: Double, upBytesPerSecond: Double) {
        self.downBytesPerSecond = downBytesPerSecond
        self.upBytesPerSecond = upBytesPerSecond
    }
}

public enum StatsMath {
    /// Percent of busy ticks between two readings; `nil` when the core layout changed or no
    /// time passed. Nice ticks count as user time, as Activity Monitor does.
    public static func cpuUsage(from previous: CPUTicks, to current: CPUTicks) -> CPUUsage? {
        guard previous.cores.count == current.cores.count, !current.cores.isEmpty else {
            return nil
        }
        var user: UInt64 = 0
        var system: UInt64 = 0
        var idle: UInt64 = 0
        for (old, new) in zip(previous.cores, current.cores) {
            // Mach tick counters are 32-bit and only grow, so wrapping subtraction is exact.
            user += UInt64(new.user &- old.user) + UInt64(new.nice &- old.nice)
            system += UInt64(new.system &- old.system)
            idle += UInt64(new.idle &- old.idle)
        }
        let all = user + system + idle
        guard all > 0 else { return nil }
        return CPUUsage(
            user: Double(user) / Double(all) * 100,
            system: Double(system) / Double(all) * 100
        )
    }

    /// Bytes counted between two 32-bit interface readings.
    public static func counterDelta(from previous: UInt32, to current: UInt32) -> UInt64 {
        if current >= previous { return UInt64(current - previous) }
        // A drop from the lower half cannot be a wrap; the interface was reset, so skip it.
        if previous < UInt32.max / 2 { return 0 }
        return UInt64(current &- previous)
    }

    /// Interfaces that appeared or vanished between readings contribute nothing.
    public static func networkRate(
        from previous: NetworkCounters, to current: NetworkCounters, elapsed: TimeInterval
    ) -> NetworkRate? {
        guard elapsed > 0 else { return nil }
        var down: UInt64 = 0
        var up: UInt64 = 0
        for (name, new) in current.interfaces {
            guard let old = previous.interfaces[name] else { continue }
            down += counterDelta(from: old.received, to: new.received)
            up += counterDelta(from: old.sent, to: new.sent)
        }
        return NetworkRate(
            downBytesPerSecond: Double(down) / elapsed,
            upBytesPerSecond: Double(up) / elapsed
        )
    }

    /// Activity Monitor's «Memory Used»: app memory (internal − purgeable) + wired + compressed.
    public static func memoryUsage(_ pages: MemoryPages, physicalMemory: UInt64) -> MemoryUsage {
        let appPages = pages.internalPages - min(pages.purgeablePages, pages.internalPages)
        let usedPages = appPages + pages.wiredPages + pages.compressedPages
        return MemoryUsage(
            usedBytes: min(usedPages * pages.pageSize, physicalMemory),
            totalBytes: physicalMemory
        )
    }
}
