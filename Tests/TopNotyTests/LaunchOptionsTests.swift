import Foundation
import Testing
import TopNotyCore

@testable import TopNoty

@Suite struct LaunchOptionsTests {
    @Test func noArgumentsMeansDefaults() {
        let options = LaunchOptions.parse([])

        #expect(options.claudeSettingsURL == nil)
        #expect(!options.opensSettingsAtLaunch)
        #expect(options.enabledModulesOverride == nil)
    }

    #if DEBUG
        @Test func developmentSwitchesAreParsed() {
            let options = LaunchOptions.parse([
                "--hook-settings", "/tmp/x/settings.json",
                "--snapshot-settings", "/tmp/x/shot.png",
                "--modules", "player,claude",
            ])

            #expect(
                options.claudeSettingsURL?.path(percentEncoded: false) == "/tmp/x/settings.json")
            #expect(options.opensSettingsAtLaunch)
            #expect(options.settingsSnapshotURL?.lastPathComponent == "shot.png")
            #expect(options.enabledModulesOverride == [.player, .claude])
        }
    #endif
}
