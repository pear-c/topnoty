import Foundation
import Testing
import TopNotyCore

@testable import TopNoty

/// The settable properties the settings view binds to with `@Bindable`.
@MainActor
@Suite struct SettingsBindingTests {
    private func makeSettings() throws -> (TopNotySettings, () -> Void) {
        let suite = "topnoty.app.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (
            TopNotySettings(defaults: defaults), { defaults.removePersistentDomain(forName: suite) }
        )
    }

    @Test func moduleFlagsReadAndWriteEnabledModules() throws {
        let (settings, cleanUp) = try makeSettings()
        defer { cleanUp() }

        settings[keyPath: TopNotySettings.enabledKeyPath(for: .tray)] = false
        #expect(settings.enabledModules == [.player, .claude, .system])
        #expect(!settings.isTrayEnabled)

        settings.isClaudeEnabled = false
        settings.isTrayEnabled = true
        settings.isSystemEnabled = false
        #expect(settings.enabledModules == [.player, .tray])
        #expect(settings.isPlayerEnabled)
        #expect(!settings.isSystemEnabled)

        settings[keyPath: TopNotySettings.enabledKeyPath(for: .system)] = true
        #expect(settings.enabledModules == [.player, .tray, .system])
    }

    @Test func everyModuleHasItsOwnFlag() throws {
        let (settings, cleanUp) = try makeSettings()
        defer { cleanUp() }

        for id in ModuleID.allCases {
            settings[keyPath: TopNotySettings.enabledKeyPath(for: id)] = false
            #expect(!settings.enabledModules.contains(id))
        }
        #expect(settings.enabledModules.isEmpty)
    }

    @Test func dismissingNoticeClearsIt() throws {
        let directory = try TemporaryDirectory()
        defer { directory.cleanUp() }
        let hook = HookController(
            settingsURL: directory.url.appending(path: "settings.json"),
            executableURL: directory.url.appending(path: "topnoty-hook"),
            appURL: directory.url
        )

        hook.notice = "안내"
        #expect(hook.isShowingNotice)

        hook.isShowingNotice = false
        #expect(hook.notice == nil)
    }

    @Test func loginToggleIsInertOutsideBundle() throws {
        let (settings, cleanUp) = try makeSettings()
        defer { cleanUp() }
        let loginItem = LoginItemController(isBundled: false, settings: settings)
        loginItem.refresh()

        loginItem.wantsEnabled = true

        #expect(!loginItem.wantsEnabled)
        #expect(!settings.launchAtLogin)
    }
}
