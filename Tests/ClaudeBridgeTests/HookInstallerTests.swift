import ClaudeProtocol
import Foundation
import Testing

@testable import ClaudeBridge

@Suite struct HookInstallerTests {
    static let hookPath = "/Applications/Top Noty.app/Contents/MacOS/topnoty-hook"

    /// Shaped like a real user file: other keys, other hooks on shared events, odd key order.
    static let fixture = """
        {
          "model": "opus",
          "permissions": {
            "allow": [
              "Bash(git status)"
            ],
            "deny": []
          },
          "hooks": {
            "Stop": [
              {
                "hooks": [
                  {
                    "type": "command",
                    "command": "say done"
                  }
                ]
              }
            ],
            "PreToolUse": [
              {
                "matcher": "Bash",
                "hooks": [
                  {
                    "type": "command",
                    "command": "~/bin/guard.sh",
                    "timeout": 10
                  }
                ]
              }
            ]
          },
          "statusLine": {
            "type": "command",
            "command": "echo \\"한글 ok\\""
          }
        }

        """

    let directory: TemporaryDirectory
    let settingsURL: URL

    init() throws {
        directory = try TemporaryDirectory()
        settingsURL = directory.url.appending(
            path: ".claude/settings.json", directoryHint: .notDirectory)
        try FileManager.default.createDirectory(
            at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    var installer: HookInstaller {
        HookInstaller(settingsURL: settingsURL, hookExecutablePath: Self.hookPath)
    }

    @Test func installMergesWithoutTouchingOtherEntries() throws {
        try writeFixture()
        let result = try installer.install()
        let installed = try JSONValue.parse(Data(contentsOf: settingsURL))
        let original = try JSONValue.parse(Self.fixture)

        #expect(installed["model"] == original["model"])
        #expect(installed["permissions"] == original["permissions"])
        #expect(installed["statusLine"] == original["statusLine"])
        #expect(installed["hooks"]?["PreToolUse"] == original["hooks"]?["PreToolUse"])
        #expect(installed.members?.map(\.key) == ["model", "permissions", "hooks", "statusLine"])
        let stopGroups = try #require(installed["hooks"]?["Stop"]?.arrayValue)
        #expect(stopGroups.count == 2)
        #expect(stopGroups.first == original["hooks"]?["Stop"]?.arrayValue?.first)
        for event in HookEventName.allCases {
            let groups = try #require(installed["hooks"]?[event.rawValue]?.arrayValue)
            #expect(groups.last == HookSettingsEditor.group(for: event, installer.command))
        }
        guard case .changed(let backup?) = result else {
            Issue.record("expected a backup, got \(result)")
            return
        }
        #expect(try String(contentsOf: backup, encoding: .utf8) == Self.fixture)
    }

    @Test func permissionEntryHasMatcherAndLongTimeout() throws {
        try writeFixture()
        try installer.install()
        let installed = try JSONValue.parse(Data(contentsOf: settingsURL))
        let group = try #require(installed["hooks"]?["PermissionRequest"]?.arrayValue?.last)
        #expect(group["matcher"] == .string("*"))
        let handler = try #require(group["hooks"]?.arrayValue?.first)
        #expect(handler["command"] == .string("'\(Self.hookPath)'"))
        #expect(handler["timeout"] == .integer(310))
        let postToolUse = try #require(installed["hooks"]?["PostToolUse"]?.arrayValue?.last)
        #expect(postToolUse["matcher"] == .string("*"))
        let stop = try #require(installed["hooks"]?["Stop"]?.arrayValue?.last)
        #expect(stop["matcher"] == nil)
    }

    @Test func installIsIdempotent() throws {
        try writeFixture()
        try installer.install()
        let once = try Data(contentsOf: settingsURL)
        #expect(try installer.install() == .unchanged)
        #expect(try Data(contentsOf: settingsURL) == once)
        #expect(try backups().count == 1)
        #expect(try installer.status() == .installed)
    }

    @Test func uninstallRestoresOriginalBytes() throws {
        try writeFixture()
        try installer.install()
        let result = try installer.uninstall()
        #expect(try String(contentsOf: settingsURL, encoding: .utf8) == Self.fixture)
        guard case .changed(let backup?) = result else {
            Issue.record("expected a backup, got \(result)")
            return
        }
        #expect(try String(contentsOf: backup, encoding: .utf8) != Self.fixture)
        #expect(try installer.uninstall() == .unchanged)
        #expect(try installer.status() == .notInstalled)
    }

    @Test func installIntoMissingFileThenUninstallLeavesEmptyObject() throws {
        #expect(try installer.status() == .notInstalled)
        guard case .changed(nil) = try installer.install() else {
            Issue.record("a new file needs no backup")
            return
        }
        #expect(try installer.status() == .installed)
        try installer.uninstall()
        #expect(try String(contentsOf: settingsURL, encoding: .utf8) == "{}\n")
    }

    @Test func movedAppIsOutdatedAndReinstallReplacesPath() throws {
        try writeFixture()
        try HookInstaller(settingsURL: settingsURL, hookExecutablePath: "/old/topnoty-hook")
            .install()
        #expect(try installer.status() == .outdated)
        try installer.install()
        let text = try String(contentsOf: settingsURL, encoding: .utf8)
        #expect(!text.contains("/old/topnoty-hook"))
        #expect(try installer.status() == .installed)
    }

    @Test func keepsUserEmptyContainersOnUninstall() throws {
        let original = "{\n  \"hooks\": {\n    \"Notification\": []\n  }\n}"
        try Data(original.utf8).write(to: settingsURL)
        try installer.install()
        try installer.uninstall()
        #expect(try String(contentsOf: settingsURL, encoding: .utf8) == original)
    }

    @Test func preservesFilePermissions() throws {
        try writeFixture()
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: settingsURL.path(percentEncoded: false))
        try installer.install()
        let attributes = try FileManager.default.attributesOfItem(
            atPath: settingsURL.path(percentEncoded: false))
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
    }

    @Test(arguments: ["{ broken", "[1, 2]", "{\"hooks\": []}", "{\"hooks\": {\"Stop\": {}}}"])
    func refusesUnexpectedFileAndLeavesIt(_ content: String) throws {
        try Data(content.utf8).write(to: settingsURL)
        #expect(throws: (any Error).self) { try installer.install() }
        #expect(throws: (any Error).self) { try installer.uninstall() }
        #expect(try String(contentsOf: settingsURL, encoding: .utf8) == content)
        #expect(try backups().isEmpty)
    }

    @Test func similarlyNamedUserHooksAreKept() throws {
        let similar = [
            "~/bin/my-topnoty-hook", "/usr/local/bin/topnoty-hook-logger.sh",
            "'/opt/topnoty-hook' --verbose", "echo topnoty-hook",
        ]
        let groups = similar.map { command in
            JSONValue.object([
                "hooks": .array([
                    .object(["type": .string("command"), "command": .string(command)])
                ])
            ])
        }
        let original = JSONValue.object(["hooks": .object(["Stop": .array(groups)])])
        try Data((original.prettyText() + "\n").utf8).write(to: settingsURL)
        try installer.install()
        try installer.uninstall()
        #expect(try JSONValue.parse(Data(contentsOf: settingsURL)) == original)
    }

    @Test(arguments: [
        ("'/Applications/Top Noty.app/Contents/MacOS/topnoty-hook'", true),
        (#"'/a/it'\''s/topnoty-hook'"#, true),
        ("\"/a b/topnoty-hook\"", true),
        ("/usr/local/bin/topnoty-hook", true),
        ("/usr/local/bin/topnoty-hook2", false),
        (#"'/a/it's/topnoty-hook'"#, false),
    ])
    func recognizesOnlyItsOwnExecutable(_ command: String, _ isOurs: Bool) {
        let handler = JSONValue.object(["type": .string("command"), "command": .string(command)])
        #expect(HookSettingsEditor.isTopNotyHandler(handler) == isOurs)
    }

    @Test func quotesPathsWithQuotes() {
        #expect(HookSettingsEditor.shellCommand(executablePath: "/a b/it's") == #"'/a b/it'\''s'"#)
    }

    private func writeFixture() throws {
        try Data(Self.fixture.utf8).write(to: settingsURL)
    }

    private func backups() throws -> [String] {
        try FileManager.default.contentsOfDirectory(
            atPath: settingsURL.deletingLastPathComponent().path(percentEncoded: false)
        ).filter { $0.contains("topnoty-backup") }
    }
}
