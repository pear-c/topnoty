import Foundation
import Testing

@testable import TopNotyCore

@MainActor
@Suite struct TopNotySettingsTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "topnoty.tests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test func defaultsWhenNothingStored() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = TopNotySettings(defaults: defaults)

        #expect(settings.launchAtLogin == false)
        #expect(settings.expandTrigger == .hover)
        #expect(settings.displayScope == .all)
        #expect(settings.enabledModules == Set(ModuleID.allCases))
        #expect(settings.accent == .lime)
    }

    @Test func roundTripsThroughUserDefaults() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = TopNotySettings(defaults: defaults)
        settings.launchAtLogin = true
        settings.expandTrigger = .click
        settings.displayScope = .builtInOnly
        settings.enabledModules = [.player, .claude]
        settings.accent = .pink

        let reloaded = TopNotySettings(defaults: defaults)

        #expect(reloaded.launchAtLogin == true)
        #expect(reloaded.expandTrigger == .click)
        #expect(reloaded.displayScope == .builtInOnly)
        #expect(reloaded.enabledModules == [.player, .claude])
        #expect(reloaded.accent == .pink)
    }

    @Test func emptyModuleSetStaysEmpty() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        TopNotySettings(defaults: defaults).enabledModules = []

        #expect(TopNotySettings(defaults: defaults).enabledModules.isEmpty)
    }

    @Test func unknownStoredValuesFallBackToDefaults() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("bogus", forKey: "expandTrigger")
        defaults.set("bogus", forKey: "accent")
        defaults.set(["player", "bogus"], forKey: "enabledModules")

        let settings = TopNotySettings(defaults: defaults)

        #expect(settings.expandTrigger == .hover)
        #expect(settings.accent == .lime)
        #expect(settings.enabledModules == [.player, .system])
    }

    @Test func systemAlertsDefaultToStandardAndRoundTrip() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = TopNotySettings(defaults: defaults)
        #expect(settings.batteryAlert == .below20)
        #expect(settings.cpuAlert == .atLeast80)
        #expect(settings.memoryAlert == .warning)

        settings.batteryAlert = .off
        settings.cpuAlert = .atLeast90
        settings.memoryAlert = .critical
        let reloaded = TopNotySettings(defaults: defaults)

        #expect(reloaded.batteryAlert == .off)
        #expect(reloaded.cpuAlert == .atLeast90)
        #expect(reloaded.memoryAlert == .critical)

        reloaded.resetSystemAlerts()
        let reset = TopNotySettings(defaults: defaults)
        #expect(reset.batteryAlert == .below20)
        #expect(reset.cpuAlert == .atLeast80)
        #expect(reset.memoryAlert == .warning)
    }

    @Test func unknownAlertValuesFallBackToStandard() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(15, forKey: "batteryAlert")
        defaults.set("bogus", forKey: "cpuAlert")
        defaults.set("bogus", forKey: "memoryAlert")

        let settings = TopNotySettings(defaults: defaults)

        #expect(settings.batteryAlert == .below20)
        #expect(settings.cpuAlert == .atLeast80)
        #expect(settings.memoryAlert == .warning)
    }

    @Test func v01ModuleSetGainsTheSystemModuleOnce() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["claude", "player"], forKey: "enabledModules")

        let upgraded = TopNotySettings(defaults: defaults)
        #expect(upgraded.enabledModules == [.player, .claude, .system])

        upgraded.enabledModules = [.player, .claude]
        #expect(TopNotySettings(defaults: defaults).enabledModules == [.player, .claude])
    }
}
