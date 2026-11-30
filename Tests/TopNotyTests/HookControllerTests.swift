import Foundation
import Testing

@testable import TopNoty

/// Every test edits a settings file inside its own temp directory, never ~/.claude (I3).
@MainActor
@Suite struct HookControllerTests {
    @MainActor
    private struct Fixture {
        let directory: TemporaryDirectory
        let settingsURL: URL
        let hookURL: URL
        let controller: HookController

        init(settings: String? = nil, hookExists: Bool = true) throws {
            directory = try TemporaryDirectory()
            settingsURL = directory.url.appending(
                path: ".claude/settings.json", directoryHint: .notDirectory)
            if let settings {
                _ = try directory.file(".claude/settings.json", contents: settings)
            }
            hookURL =
                hookExists
                ? try directory.file("TopNoty.app/Contents/MacOS/topnoty-hook", executable: true)
                : directory.url.appending(path: "missing/topnoty-hook")
            controller = HookController(
                settingsURL: settingsURL,
                executableURL: hookURL,
                appURL: hookURL.deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent()
            )
        }

        func settingsText() throws -> String {
            try String(contentsOf: settingsURL, encoding: .utf8)
        }
    }

    @Test func missingSettingsFileIsNotInstalled() throws {
        let fixture = try Fixture()
        defer { fixture.directory.cleanUp() }

        fixture.controller.refresh()

        #expect(fixture.controller.status == .notInstalled)
        #expect(fixture.controller.canInstall)
        #expect(!fixture.controller.canUninstall)
    }

    @Test func installThenUninstallRoundTripsWithBackup() throws {
        let original = "{\n  \"model\": \"opus\"\n}\n"
        let fixture = try Fixture(settings: original)
        defer { fixture.directory.cleanUp() }

        fixture.controller.install()

        #expect(fixture.controller.status == .installed)
        #expect(try fixture.settingsText().contains("topnoty-hook"))
        #expect(fixture.controller.notice?.contains("settings.json.topnoty-backup-") == true)
        #expect(fixture.controller.canUninstall)

        fixture.controller.uninstall()

        #expect(fixture.controller.status == .notInstalled)
        #expect(try fixture.settingsText() == original)
    }

    @Test func reinstallingUnchangedSettingsReportsNothingToDo() throws {
        let fixture = try Fixture(settings: "{}\n")
        defer { fixture.directory.cleanUp() }
        fixture.controller.install()

        fixture.controller.install()

        #expect(fixture.controller.notice == "바꿀 내용이 없습니다.")
    }

    @Test func brokenJSONIsReportedAndLeftAlone() throws {
        let broken = "{ not json"
        let fixture = try Fixture(settings: broken)
        defer { fixture.directory.cleanUp() }

        fixture.controller.refresh()

        guard case .unreadable(let reason) = fixture.controller.status else {
            Issue.record("expected unreadable, got \(fixture.controller.status)")
            return
        }
        #expect(reason.contains("JSON"))
        #expect(!fixture.controller.canInstall)
        #expect(try fixture.settingsText() == broken)
    }

    @Test func missingHookBinaryBlocksInstall() throws {
        let fixture = try Fixture(hookExists: false)
        defer { fixture.directory.cleanUp() }

        fixture.controller.refresh()

        #expect(fixture.controller.status == .missingExecutable)
        #expect(!fixture.controller.canInstall)
    }

    @Test func quarantinedAppIsNotInstalledAndExplainsXattr() throws {
        let original = "{}\n"
        let fixture = try Fixture(settings: original)
        defer { fixture.directory.cleanUp() }
        try setQuarantine(on: fixture.hookURL)

        fixture.controller.install()

        #expect(fixture.controller.status == .quarantined)
        #expect(try fixture.settingsText() == original)
        let notice = try #require(fixture.controller.notice)
        #expect(notice.contains("xattr -dr com.apple.quarantine"))
        #expect(notice.contains("TopNoty.app"))
        #expect(Quarantine.isQuarantined(fixture.hookURL))
    }
}
