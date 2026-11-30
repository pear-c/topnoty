import Foundation

/// Raw values rank the alerts when several are active: battery > memory > CPU.
public enum SystemAlert: Int, Sendable, Comparable, CaseIterable {
    case cpu = 1
    case memory = 2
    case battery = 3

    public static func < (lhs: SystemAlert, rhs: SystemAlert) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct AlertThresholds: Sendable, Equatable {
    public var batteryBelow: Int?
    public var cpuAtLeast: Int?
    public var memoryAtLeast: MemoryPressure?

    public init(batteryBelow: Int?, cpuAtLeast: Int?, memoryAtLeast: MemoryPressure?) {
        self.batteryBelow = batteryBelow
        self.cpuAtLeast = cpuAtLeast
        self.memoryAtLeast = memoryAtLeast
    }

    public static let standard = AlertThresholds(
        batteryBelow: 20, cpuAtLeast: 80, memoryAtLeast: .warning)
}

public struct AlertTiming: Sendable, Equatable {
    public var cpuSustain: TimeInterval = 30
    public var cpuRecovery: TimeInterval = 10
    public var cpuRecoveryMargin: Double = 10
    public var batteryRecoveryMargin = 2
    public var bannerDuration: TimeInterval = 10

    public init() {}
}

public struct AlertReading: Sendable, Equatable {
    public var cpuPercent: Double?
    public var pressure: MemoryPressure
    public var battery: BatteryReading?

    public init(cpuPercent: Double?, pressure: MemoryPressure, battery: BatteryReading?) {
        self.cpuPercent = cpuPercent
        self.pressure = pressure
        self.battery = battery
    }
}

/// Decides which threshold alerts are active, with hysteresis so values hovering at a
/// threshold do not flicker, and which one the collapsed notch shows right after entry.
public struct AlertMonitor: Sendable, Equatable {
    public let timing: AlertTiming
    public private(set) var enteredAt: [SystemAlert: TimeInterval] = [:]
    private var cpuHighSince: TimeInterval?
    private var cpuLowSince: TimeInterval?

    public init(timing: AlertTiming = AlertTiming()) {
        self.timing = timing
    }

    public var active: Set<SystemAlert> { Set(enteredAt.keys) }

    public mutating func update(
        _ reading: AlertReading, thresholds: AlertThresholds, at time: TimeInterval
    ) {
        set(.battery, batteryActive(reading.battery, thresholds.batteryBelow), at: time)
        set(.memory, memoryActive(reading.pressure, thresholds.memoryAtLeast), at: time)
        set(.cpu, cpuActive(reading.cpuPercent, thresholds.cpuAtLeast, at: time), at: time)
    }

    /// The highest-ranked alert still inside its banner window.
    public func banner(at time: TimeInterval) -> SystemAlert? {
        enteredAt.filter { time < $0.value + timing.bannerDuration }.keys.max()
    }

    /// When the current banner set next changes on its own, so a caller can wake then.
    public func nextBannerChange(after time: TimeInterval) -> TimeInterval? {
        enteredAt.values.map { $0 + timing.bannerDuration }.filter { $0 > time }.min()
    }

    private mutating func set(_ alert: SystemAlert, _ isActive: Bool, at time: TimeInterval) {
        if !isActive {
            enteredAt[alert] = nil
        } else if enteredAt[alert] == nil {
            enteredAt[alert] = time
        }
    }

    private func batteryActive(_ battery: BatteryReading?, _ below: Int?) -> Bool {
        guard let battery, let below, !battery.isCharging, !battery.isOnExternalPower else {
            return false
        }
        if enteredAt[.battery] != nil {
            return battery.percent < below + timing.batteryRecoveryMargin
        }
        return battery.percent < below
    }

    private func memoryActive(_ pressure: MemoryPressure, _ atLeast: MemoryPressure?) -> Bool {
        guard let atLeast else { return false }
        if enteredAt[.memory] != nil { return pressure > .normal }
        return pressure >= atLeast
    }

    private mutating func cpuActive(_ percent: Double?, _ atLeast: Int?, at time: TimeInterval)
        -> Bool
    {
        guard let atLeast else {
            cpuHighSince = nil
            cpuLowSince = nil
            return false
        }
        let isActive = enteredAt[.cpu] != nil
        guard let percent else { return isActive }
        let threshold = Double(atLeast)
        cpuHighSince = percent >= threshold ? (cpuHighSince ?? time) : nil
        cpuLowSince = percent < threshold - timing.cpuRecoveryMargin ? (cpuLowSince ?? time) : nil
        if isActive {
            guard let lowSince = cpuLowSince else { return true }
            return time - lowSince < timing.cpuRecovery
        }
        guard let highSince = cpuHighSince else { return false }
        return time - highSince >= timing.cpuSustain
    }
}
