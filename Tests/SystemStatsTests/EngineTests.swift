import Foundation
import Testing

@testable import SystemStats

@Suite struct EngineTests {
    @Test func firstSampleHasMemoryButNoRates() {
        var engine = SystemStatsEngine()
        engine.ingest(
            Fixture.raw(cpu: Fixture.ticks(user: 0, system: 0, idle: 0)), at: 0,
            thresholds: .standard)

        #expect(engine.snapshot.cpu == nil)
        #expect(engine.snapshot.network == nil)
        #expect(engine.snapshot.memory?.percent == 25)
        #expect(engine.snapshot.memoryHistory.values == [25])
    }

    @Test func secondSampleYieldsCpuAndNetworkRates() {
        var engine = SystemStatsEngine()
        let before = NetworkCounters(interfaces: ["en0": InterfaceBytes(received: 0, sent: 0)])
        let after = NetworkCounters(interfaces: [
            "en0": InterfaceBytes(received: 8192, sent: 1024)
        ])
        engine.ingest(
            Fixture.raw(cpu: Fixture.ticks(user: 0, system: 0, idle: 0), network: before), at: 10,
            thresholds: .standard)
        engine.ingest(
            Fixture.raw(cpu: Fixture.ticks(user: 30, system: 12, idle: 58), network: after),
            at: 11, thresholds: .standard)

        #expect(engine.snapshot.cpu?.total == 42)
        #expect(engine.snapshot.cpuHistory.values == [42])
        #expect(
            engine.snapshot.network == NetworkRate(downBytesPerSecond: 8192, upBytesPerSecond: 1024)
        )
        #expect(engine.snapshot.downHistory.values == [8192])
    }

    @Test func alertsUseTheSampleTime() {
        var engine = SystemStatsEngine()
        engine.ingest(Fixture.raw(battery: Fixture.battery(12)), at: 50, thresholds: .standard)

        #expect(engine.alerts.active == [.battery])
        #expect(engine.alerts.banner(at: 59) == .battery)
        #expect(engine.alerts.banner(at: 60) == nil)
    }

    @Test func historyKeepsTheLatestTwentyEight() {
        var history = SampleHistory()
        for value in 1...40 { history.append(Double(value)) }

        #expect(history.values.count == 28)
        #expect(history.values.first == 13)
        #expect(history.values.last == 40)
    }

    @Test func samplingIsFasterWhilePanelIsVisible() {
        #expect(SamplingPolicy.interval(panelVisible: true) == 1)
        #expect(SamplingPolicy.interval(panelVisible: false) == 5)
    }

    @Test func samplingWakesEarlyForBannerExpiry() {
        #expect(SamplingPolicy.delay(panelVisible: false, now: 100, nextBannerChange: 102) == 2)
        #expect(SamplingPolicy.delay(panelVisible: false, now: 100, nextBannerChange: 108) == 5)
        #expect(SamplingPolicy.delay(panelVisible: true, now: 100, nextBannerChange: 102) == 1)
        #expect(SamplingPolicy.delay(panelVisible: false, now: 100, nextBannerChange: nil) == 5)
    }
}
