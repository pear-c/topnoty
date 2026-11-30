import Darwin
import Foundation
import IOKit.ps
import Testing

@testable import SystemStats

@Suite struct LiveSamplerTests {
    @Test func readsCpuAndMemoryCountersOnThisMac() throws {
        let sampler = LiveSystemSampler()

        let cpu = try #require(sampler.cpuTicks())
        let memory = try #require(sampler.memoryPages())

        #expect(cpu.cores.count == ProcessInfo.processInfo.processorCount)
        #expect(memory.pageSize > 0)
        #expect(sampler.sample().physicalMemory == ProcessInfo.processInfo.physicalMemory)
    }

    @Test func networkCountersSkipLoopback() throws {
        let counters = try #require(LiveSystemSampler().networkCounters())

        #expect(counters.interfaces["lo0"] == nil)
    }

    @Test func interfaceFilterKeepsUpLinkLayerOnly() {
        let link = sa_family_t(AF_LINK)
        let up = UInt32(IFF_UP)

        #expect(InterfaceFilter.counts(family: link, flags: up))
        #expect(!InterfaceFilter.counts(family: link, flags: up | UInt32(IFF_LOOPBACK)))
        #expect(!InterfaceFilter.counts(family: link, flags: 0))
        #expect(!InterfaceFilter.counts(family: sa_family_t(AF_INET), flags: up))
    }

    @Test func parsesBatteryDescription() throws {
        let description: [String: Any] = [
            kIOPSCurrentCapacityKey: 45,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: false,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue,
            kIOPSTimeToEmptyKey: 130,
        ]

        let reading = try #require(BatteryDescription.reading(from: description))

        #expect(
            reading
                == BatteryReading(
                    percent: 45, isCharging: false, isOnExternalPower: false, minutesToEmpty: 130))
    }

    @Test func batteryDescriptionEdgeCases() throws {
        let charging: [String: Any] = [
            kIOPSCurrentCapacityKey: 80,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: true,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
            kIOPSTimeToEmptyKey: -1,
        ]
        let reading = try #require(BatteryDescription.reading(from: charging))

        #expect(reading.isCharging && reading.isOnExternalPower)
        #expect(reading.minutesToEmpty == nil)
        #expect(BatteryDescription.reading(from: nil) == nil)
        #expect(BatteryDescription.reading(from: [kIOPSCurrentCapacityKey: 5]) == nil)
    }
}
