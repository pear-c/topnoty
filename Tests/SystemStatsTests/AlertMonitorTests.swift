import Foundation
import Testing

@testable import SystemStats

@Suite struct AlertMonitorTests {
    private let standard = AlertThresholds.standard

    private func reading(
        cpu: Double? = 10, pressure: MemoryPressure = .normal, battery: BatteryReading? = nil
    ) -> AlertReading {
        AlertReading(cpuPercent: cpu, pressure: pressure, battery: battery)
    }

    private func feed(
        _ monitor: inout AlertMonitor, cpu: Double, from start: TimeInterval,
        through end: TimeInterval, every step: TimeInterval = 5
    ) {
        for time in stride(from: start, through: end, by: step) {
            monitor.update(reading(cpu: cpu), thresholds: standard, at: time)
        }
    }

    @Test func batteryBelowThresholdEntersUnlessCharging() {
        var monitor = AlertMonitor()
        monitor.update(
            reading(battery: Fixture.battery(19, charging: true)), thresholds: standard, at: 0)
        #expect(monitor.active.isEmpty)
        monitor.update(
            reading(battery: Fixture.battery(19, external: true)), thresholds: standard, at: 1)
        #expect(monitor.active.isEmpty)
        monitor.update(reading(battery: Fixture.battery(20)), thresholds: standard, at: 2)
        #expect(monitor.active.isEmpty)
        monitor.update(reading(battery: Fixture.battery(19)), thresholds: standard, at: 3)
        #expect(monitor.active == [.battery])
    }

    @Test func batteryClearsAtTwentyTwoOrWhenChargingStarts() {
        var monitor = AlertMonitor()
        monitor.update(reading(battery: Fixture.battery(18)), thresholds: standard, at: 0)
        monitor.update(reading(battery: Fixture.battery(21)), thresholds: standard, at: 5)
        #expect(monitor.active == [.battery])
        monitor.update(reading(battery: Fixture.battery(22)), thresholds: standard, at: 10)
        #expect(monitor.active.isEmpty)

        monitor.update(reading(battery: Fixture.battery(18)), thresholds: standard, at: 15)
        monitor.update(
            reading(battery: Fixture.battery(18, charging: true)), thresholds: standard, at: 20)
        #expect(monitor.active.isEmpty)
    }

    @Test func cpuNeedsThirtySecondsAboveThreshold() {
        var monitor = AlertMonitor()
        feed(&monitor, cpu: 85, from: 0, through: 25)
        #expect(monitor.active.isEmpty)
        monitor.update(reading(cpu: 85), thresholds: standard, at: 30)
        #expect(monitor.active == [.cpu])
    }

    @Test func shortCpuSpikeRestartsTheSustainWindow() {
        var monitor = AlertMonitor()
        feed(&monitor, cpu: 90, from: 0, through: 20)
        monitor.update(reading(cpu: 79), thresholds: standard, at: 25)
        feed(&monitor, cpu: 90, from: 30, through: 55)
        #expect(monitor.active.isEmpty)
        monitor.update(reading(cpu: 90), thresholds: standard, at: 60)
        #expect(monitor.active == [.cpu])
    }

    @Test func cpuStaysActiveBetweenSeventyAndThreshold() {
        var monitor = AlertMonitor()
        feed(&monitor, cpu: 90, from: 0, through: 30)
        feed(&monitor, cpu: 75, from: 35, through: 120)
        #expect(monitor.active == [.cpu])
    }

    @Test func cpuClearsAfterTenSecondsBelowSeventy() {
        var monitor = AlertMonitor()
        feed(&monitor, cpu: 90, from: 0, through: 30)
        monitor.update(reading(cpu: 60), thresholds: standard, at: 35)
        monitor.update(reading(cpu: 60), thresholds: standard, at: 40)
        #expect(monitor.active == [.cpu])
        monitor.update(reading(cpu: 60), thresholds: standard, at: 45)
        #expect(monitor.active.isEmpty)
    }

    @Test func cpuDipThatRecoversDoesNotClear() {
        var monitor = AlertMonitor()
        feed(&monitor, cpu: 90, from: 0, through: 30)
        monitor.update(reading(cpu: 60), thresholds: standard, at: 35)
        monitor.update(reading(cpu: 72), thresholds: standard, at: 40)
        monitor.update(reading(cpu: 60), thresholds: standard, at: 45)
        #expect(monitor.active == [.cpu])
    }

    @Test func missingCpuReadingKeepsState() {
        var monitor = AlertMonitor()
        feed(&monitor, cpu: 90, from: 0, through: 30)
        monitor.update(reading(cpu: nil), thresholds: standard, at: 100)
        #expect(monitor.active == [.cpu])
    }

    @Test func memoryFollowsPressureLevel() {
        var monitor = AlertMonitor()
        monitor.update(reading(pressure: .warning), thresholds: standard, at: 0)
        #expect(monitor.active == [.memory])
        monitor.update(reading(pressure: .normal), thresholds: standard, at: 5)
        #expect(monitor.active.isEmpty)

        let criticalOnly = AlertThresholds(
            batteryBelow: nil, cpuAtLeast: nil, memoryAtLeast: .critical)
        monitor.update(reading(pressure: .warning), thresholds: criticalOnly, at: 10)
        #expect(monitor.active.isEmpty)
        monitor.update(reading(pressure: .critical), thresholds: criticalOnly, at: 15)
        #expect(monitor.active == [.memory])
    }

    @Test func criticalSettingEntersAtCriticalButClearsOnlyAtNormal() {
        var monitor = AlertMonitor()
        let criticalOnly = AlertThresholds(
            batteryBelow: nil, cpuAtLeast: nil, memoryAtLeast: .critical)
        monitor.update(reading(pressure: .warning), thresholds: criticalOnly, at: 0)
        #expect(monitor.active.isEmpty)
        monitor.update(reading(pressure: .critical), thresholds: criticalOnly, at: 5)
        #expect(monitor.active == [.memory])
        monitor.update(reading(pressure: .warning), thresholds: criticalOnly, at: 10)
        #expect(monitor.active == [.memory])
        #expect(monitor.enteredAt[.memory] == 5)
        monitor.update(reading(pressure: .normal), thresholds: criticalOnly, at: 15)
        #expect(monitor.active.isEmpty)
    }

    @Test func turningAThresholdOffClearsItsAlert() {
        var monitor = AlertMonitor()
        monitor.update(
            reading(pressure: .critical, battery: Fixture.battery(5)), thresholds: standard, at: 0)
        #expect(monitor.active == [.battery, .memory])

        let off = AlertThresholds(batteryBelow: nil, cpuAtLeast: nil, memoryAtLeast: nil)
        monitor.update(
            reading(pressure: .critical, battery: Fixture.battery(5)), thresholds: off, at: 5)
        #expect(monitor.active.isEmpty)
    }

    @Test func bannerShowsForTenSecondsAfterEntry() {
        var monitor = AlertMonitor()
        monitor.update(reading(pressure: .warning), thresholds: standard, at: 100)
        #expect(monitor.banner(at: 100) == .memory)
        #expect(monitor.banner(at: 109.9) == .memory)
        #expect(monitor.banner(at: 110) == nil)
        #expect(monitor.active == [.memory])
    }

    @Test func bannerReturnsOnlyAfterClearAndReentry() {
        var monitor = AlertMonitor()
        monitor.update(reading(pressure: .warning), thresholds: standard, at: 0)
        monitor.update(reading(pressure: .warning), thresholds: standard, at: 60)
        #expect(monitor.banner(at: 60) == nil)
        monitor.update(reading(pressure: .normal), thresholds: standard, at: 65)
        monitor.update(reading(pressure: .warning), thresholds: standard, at: 70)
        #expect(monitor.banner(at: 70) == .memory)
    }

    @Test func bannerPrefersBatteryThenMemoryThenCpu() {
        var monitor = AlertMonitor()
        feed(&monitor, cpu: 90, from: 0, through: 25)
        monitor.update(
            AlertReading(cpuPercent: 90, pressure: .warning, battery: Fixture.battery(10)),
            thresholds: standard, at: 30)
        #expect(monitor.active == [.cpu, .memory, .battery])
        #expect(monitor.banner(at: 30) == .battery)

        monitor.update(
            AlertReading(
                cpuPercent: 90, pressure: .warning, battery: Fixture.battery(10, charging: true)),
            thresholds: standard, at: 35)
        #expect(monitor.banner(at: 35) == .memory)
    }

    @Test func nextBannerChangeIsTheEarliestExpiry() {
        var monitor = AlertMonitor()
        monitor.update(reading(pressure: .warning), thresholds: standard, at: 100)
        monitor.update(
            reading(pressure: .warning, battery: Fixture.battery(5)), thresholds: standard, at: 104)

        #expect(monitor.nextBannerChange(after: 104) == 110)
        #expect(monitor.nextBannerChange(after: 110) == 114)
        #expect(monitor.nextBannerChange(after: 114) == nil)
    }
}
