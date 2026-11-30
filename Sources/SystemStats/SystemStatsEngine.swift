import Foundation

public struct SampleHistory: Sendable, Equatable {
    public static let defaultCapacity = 28

    public let capacity: Int
    public private(set) var values: [Double] = []

    public init(capacity: Int = SampleHistory.defaultCapacity) {
        self.capacity = capacity
    }

    public mutating func append(_ value: Double) {
        values.append(value)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
}

public struct SystemSnapshot: Sendable, Equatable {
    public var cpu: CPUUsage?
    public var memory: MemoryUsage?
    public var pressure: MemoryPressure = .normal
    public var battery: BatteryReading?
    public var network: NetworkRate?
    public var cpuHistory = SampleHistory()
    public var memoryHistory = SampleHistory()
    public var downHistory = SampleHistory()
    public var upHistory = SampleHistory()

    public init() {}
}

/// Turns successive raw readings into rates, percentages and alerts. Pure: time is passed in.
public struct SystemStatsEngine: Sendable {
    public private(set) var snapshot = SystemSnapshot()
    public private(set) var alerts: AlertMonitor
    private var previous: (raw: RawSample, time: TimeInterval)?

    public init(timing: AlertTiming = AlertTiming()) {
        alerts = AlertMonitor(timing: timing)
    }

    /// Forgets the last counters so the first sample after a pause is not averaged over it.
    public mutating func resetCounters() {
        previous = nil
        snapshot.cpu = nil
        snapshot.network = nil
    }

    public mutating func ingest(
        _ raw: RawSample, at time: TimeInterval, thresholds: AlertThresholds
    ) {
        let last = previous
        previous = (raw, time)
        snapshot.pressure = raw.pressure
        snapshot.battery = raw.battery
        let memory = raw.memory.map {
            StatsMath.memoryUsage($0, physicalMemory: raw.physicalMemory)
        }
        snapshot.memory = memory
        if let memory { snapshot.memoryHistory.append(memory.percent) }
        if let last, time > last.time {
            ingestDeltas(from: last.raw, to: raw, elapsed: time - last.time)
        }
        alerts.update(
            AlertReading(
                cpuPercent: snapshot.cpu?.total, pressure: raw.pressure, battery: raw.battery),
            thresholds: thresholds,
            at: time
        )
    }

    private mutating func ingestDeltas(
        from old: RawSample, to new: RawSample, elapsed: TimeInterval
    ) {
        if let before = old.cpu, let after = new.cpu,
            let usage = StatsMath.cpuUsage(from: before, to: after)
        {
            snapshot.cpu = usage
            snapshot.cpuHistory.append(usage.total)
        }
        if let before = old.network, let after = new.network,
            let rate = StatsMath.networkRate(from: before, to: after, elapsed: elapsed)
        {
            snapshot.network = rate
            snapshot.downHistory.append(rate.downBytesPerSecond)
            snapshot.upHistory.append(rate.upBytesPerSecond)
        }
    }
}

public enum SamplingPolicy {
    public static let visibleInterval: TimeInterval = 1
    public static let hiddenInterval: TimeInterval = 5

    public static func interval(panelVisible: Bool) -> TimeInterval {
        panelVisible ? visibleInterval : hiddenInterval
    }

    /// Sleeps until the next sample, or sooner if a banner is due to come down before then.
    public static func delay(
        panelVisible: Bool, now: TimeInterval, nextBannerChange: TimeInterval?
    ) -> TimeInterval {
        let interval = interval(panelVisible: panelVisible)
        guard let change = nextBannerChange, change > now else { return interval }
        return min(interval, change - now)
    }
}
