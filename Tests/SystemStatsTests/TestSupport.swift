import Foundation
import os

@testable import SystemStats

enum Fixture {
    static let gibibyte: UInt64 = 1024 * 1024 * 1024

    static func ticks(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32 = 0) -> CPUTicks {
        CPUTicks(cores: [CoreTicks(user: user, system: system, idle: idle, nice: nice)])
    }

    static func battery(_ percent: Int, charging: Bool = false, external: Bool = false)
        -> BatteryReading
    {
        BatteryReading(
            percent: percent, isCharging: charging, isOnExternalPower: external,
            minutesToEmpty: 90)
    }

    static func raw(
        cpu: CPUTicks? = nil,
        pressure: MemoryPressure = .normal,
        battery: BatteryReading? = nil,
        network: NetworkCounters? = nil
    ) -> RawSample {
        RawSample(
            cpu: cpu,
            memory: MemoryPages(
                pageSize: 16384, internalPages: 262_144, purgeablePages: 0, wiredPages: 0,
                compressedPages: 0),
            physicalMemory: 16 * gibibyte,
            pressure: pressure,
            battery: battery,
            network: network
        )
    }
}

/// A sampler whose next reading the test sets.
final class ScriptedSampler: SystemSampling {
    private let next = OSAllocatedUnfairLock(initialState: Fixture.raw())

    func set(_ sample: RawSample) {
        next.withLock { $0 = sample }
    }

    func sample() -> RawSample {
        next.withLock { $0 }
    }
}

final class ManualClock: Sendable {
    private let now = OSAllocatedUnfairLock(initialState: TimeInterval(1000))

    var time: TimeInterval { now.withLock { $0 } }

    func advance(_ seconds: TimeInterval) {
        now.withLock { $0 += seconds }
    }
}

final class SleepRecorder: Sendable {
    private let durations = OSAllocatedUnfairLock(initialState: [Duration]())

    var recorded: [Duration] { durations.withLock { $0 } }

    func record(_ duration: Duration) {
        durations.withLock { $0.append(duration) }
    }
}
