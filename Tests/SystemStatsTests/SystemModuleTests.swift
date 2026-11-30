import Foundation
import Testing
import TopNotyCore

@testable import SystemStats

@MainActor
@Suite struct SystemModuleTests {
    private let sampler = ScriptedSampler()
    private let clock = ManualClock()
    private let sleeps = SleepRecorder()

    private func makeModule() throws -> (SystemModule, UserDefaults, String) {
        let suite = "topnoty.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let clock = clock
        let sleeps = sleeps
        let module = SystemModule(
            settings: TopNotySettings(defaults: defaults),
            sampler: sampler,
            clock: { clock.time },
            sleep: { duration in
                sleeps.record(duration)
                try await Task.sleep(for: .seconds(3600))
            }
        )
        return (module, defaults, suite)
    }

    @Test func tickWaitsFiveSecondsHiddenAndOneVisible() throws {
        let (module, defaults, suite) = try makeModule()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(module.tick() == 5)
        module.panelVisibilityChanged(true)
        #expect(module.tick() == 1)
        module.panelVisibilityChanged(false)
        #expect(module.tick() == 5)
    }

    @Test func lowBatteryShowsLowestPriorityActivityForTenSeconds() throws {
        let (module, defaults, suite) = try makeModule()
        defer { defaults.removePersistentDomain(forName: suite) }
        sampler.set(Fixture.raw(battery: Fixture.battery(15)))

        #expect(module.tick() == 5)
        let activity = try #require(module.liveActivity)
        #expect(activity.id == .system)
        #expect(activity.priority == LiveActivityPriority.systemAlert)
        #expect(activity.priority < LiveActivityPriority.nowPlaying)

        clock.advance(8)
        #expect(module.tick() == 2)
        #expect(module.banner == .battery)
        clock.advance(2)
        _ = module.tick()
        #expect(module.liveActivity == nil)
        #expect(module.activeAlerts == [.battery])
    }

    @Test func thresholdsFollowSettings() throws {
        let (module, defaults, suite) = try makeModule()
        defer { defaults.removePersistentDomain(forName: suite) }
        sampler.set(Fixture.raw(battery: Fixture.battery(25)))

        _ = module.tick()
        #expect(module.activeAlerts.isEmpty)

        module.settings.batteryAlert = .below30
        clock.advance(5)
        _ = module.tick()
        #expect(module.activeAlerts == [.battery])

        module.settings.batteryAlert = .off
        clock.advance(5)
        _ = module.tick()
        #expect(module.activeAlerts.isEmpty)
    }

    @Test func settingsMapToThresholds() {
        #expect(
            AlertThresholds(battery: .below20, cpu: .atLeast80, memory: .warning) == .standard)
        #expect(
            AlertThresholds(battery: .off, cpu: .off, memory: .off)
                == AlertThresholds(batteryBelow: nil, cpuAtLeast: nil, memoryAtLeast: nil))
        #expect(
            AlertThresholds(battery: .below10, cpu: .atLeast90, memory: .critical)
                == AlertThresholds(batteryBelow: 10, cpuAtLeast: 90, memoryAtLeast: .critical))
    }

    @Test func loopSwitchesIntervalWithPanelAndStops() async throws {
        let (module, defaults, suite) = try makeModule()
        defer { defaults.removePersistentDomain(forName: suite) }

        await module.start()
        try await waitUntil { sleeps.recorded.count == 1 }
        #expect(sleeps.recorded == [.seconds(5)])

        module.panelVisibilityChanged(true)
        try await waitUntil { sleeps.recorded.count == 2 }
        #expect(sleeps.recorded.last == .seconds(1))

        module.stop()
        #expect(module.isRunning == false)
        #expect(module.liveActivity == nil)
    }

    @Test func stopClearsBannerAndPanelChangeWhileStoppedDoesNotStart() throws {
        let (module, defaults, suite) = try makeModule()
        defer { defaults.removePersistentDomain(forName: suite) }
        sampler.set(Fixture.raw(pressure: .critical))
        _ = module.tick()
        #expect(module.banner == .memory)

        module.stop()
        module.panelVisibilityChanged(true)

        #expect(module.banner == nil)
        #expect(module.isRunning == false)
    }

    @Test func restartMeasuresAgainInsteadOfAveragingThePause() throws {
        let (module, defaults, suite) = try makeModule()
        defer { defaults.removePersistentDomain(forName: suite) }
        let network = { (bytes: UInt32) in
            NetworkCounters(interfaces: ["en0": InterfaceBytes(received: bytes, sent: bytes / 4)])
        }
        sampler.set(Fixture.raw(network: network(0)))
        _ = module.tick()
        clock.advance(1)
        sampler.set(Fixture.raw(network: network(4096)))
        _ = module.tick()
        #expect(module.snapshot.network?.downBytesPerSecond == 4096)

        module.stop()
        #expect(module.snapshot.network == nil)
        clock.advance(3600)
        sampler.set(Fixture.raw(network: network(8192)))
        _ = module.tick()
        #expect(module.snapshot.network == nil)
        #expect(SystemText.rate(module.snapshot.network?.downBytesPerSecond) == "측정 중")

        clock.advance(1)
        sampler.set(Fixture.raw(network: network(16384)))
        _ = module.tick()
        #expect(module.snapshot.network?.downBytesPerSecond == 8192)
    }

    private func waitUntil(_ condition: @escaping () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(condition())
    }
}
