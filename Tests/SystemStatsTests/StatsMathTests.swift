import Foundation
import Testing

@testable import SystemStats

@Suite struct StatsMathTests {
    @Test func cpuTickDeltaBecomesPercent() throws {
        let before = Fixture.ticks(user: 100, system: 50, idle: 850)
        let after = Fixture.ticks(user: 130, system: 62, idle: 908, nice: 0)

        let usage = try #require(StatsMath.cpuUsage(from: before, to: after))

        #expect(usage.user == 30)
        #expect(usage.system == 12)
        #expect(usage.total == 42)
    }

    @Test func niceTicksCountAsUser() throws {
        let before = Fixture.ticks(user: 0, system: 0, idle: 0, nice: 0)
        let after = Fixture.ticks(user: 10, system: 0, idle: 80, nice: 10)

        #expect(try #require(StatsMath.cpuUsage(from: before, to: after)).user == 20)
    }

    @Test func cpuTicksSumAcrossCores() throws {
        let before = CPUTicks(cores: [
            CoreTicks(user: 0, system: 0, idle: 0, nice: 0),
            CoreTicks(user: 0, system: 0, idle: 0, nice: 0),
        ])
        let after = CPUTicks(cores: [
            CoreTicks(user: 100, system: 0, idle: 0, nice: 0),
            CoreTicks(user: 0, system: 0, idle: 100, nice: 0),
        ])

        #expect(try #require(StatsMath.cpuUsage(from: before, to: after)).total == 50)
    }

    @Test func cpuTickCounterWrapsAround() throws {
        let before = Fixture.ticks(user: UInt32.max - 9, system: 0, idle: UInt32.max - 29)
        let after = Fixture.ticks(user: 10, system: 0, idle: 30)

        let usage = try #require(StatsMath.cpuUsage(from: before, to: after))

        #expect(usage.user == 25)
    }

    @Test func cpuUsageNeedsSameCoresAndElapsedTicks() {
        let one = Fixture.ticks(user: 1, system: 1, idle: 1)
        let two = CPUTicks(cores: one.cores + one.cores)

        #expect(StatsMath.cpuUsage(from: one, to: two) == nil)
        #expect(StatsMath.cpuUsage(from: one, to: one) == nil)
        #expect(StatsMath.cpuUsage(from: CPUTicks(cores: []), to: CPUTicks(cores: [])) == nil)
    }

    @Test func counterDeltaHandlesWrapAndReset() {
        #expect(StatsMath.counterDelta(from: 100, to: 600) == 500)
        #expect(StatsMath.counterDelta(from: UInt32.max - 99, to: 400) == 500)
        #expect(StatsMath.counterDelta(from: 1_000_000, to: 20) == 0)
    }

    @Test func networkRateDividesByElapsedAndSkipsNewInterfaces() throws {
        let before = NetworkCounters(interfaces: [
            "en0": InterfaceBytes(received: 1000, sent: 500)
        ])
        let after = NetworkCounters(interfaces: [
            "en0": InterfaceBytes(received: 11_000, sent: 2500),
            "utun3": InterfaceBytes(received: 9_999_999, sent: 9_999_999),
        ])

        let rate = try #require(StatsMath.networkRate(from: before, to: after, elapsed: 2))

        #expect(rate.downBytesPerSecond == 5000)
        #expect(rate.upBytesPerSecond == 1000)
    }

    @Test func networkRateNeedsElapsedTime() {
        let counters = NetworkCounters(interfaces: [:])

        #expect(StatsMath.networkRate(from: counters, to: counters, elapsed: 0) == nil)
    }

    @Test func memoryUsageMatchesActivityMonitorFormula() {
        let pages = MemoryPages(
            pageSize: 16384, internalPages: 400_000, purgeablePages: 50_000, wiredPages: 150_000,
            compressedPages: 100_000)

        let usage = StatsMath.memoryUsage(pages, physicalMemory: 16 * Fixture.gibibyte)

        #expect(usage.usedBytes == 600_000 * 16384)
        #expect(abs(usage.percent - 57.22) < 0.01)
    }

    @Test func memoryUsageIsCappedAtPhysicalMemory() {
        let pages = MemoryPages(
            pageSize: 16384, internalPages: 10, purgeablePages: 20, wiredPages: 2_000_000,
            compressedPages: 0)

        let usage = StatsMath.memoryUsage(pages, physicalMemory: Fixture.gibibyte)

        #expect(usage.percent == 100)
    }
}
