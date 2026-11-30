import ClaudeProtocol
import Foundation
import Testing

@testable import ClaudeBridge

/// Every test writes a settings file in its own temp directory, never ~/.claude (I3).
@Suite struct StatusLineInstallerTests {
    static let hookPath = "/Applications/Top Noty.app/Contents/MacOS/topnoty-hook"
    /// Shaped like a tool-managed statusLine: quotes, `$`, `;` and `||` in one long command.
    static let toolCommand =
        #"if [ -n "${PANE_KEY-}" ] && [ -f "${HOME-}/.tool/statusline.sh" ]; then "#
        + #"/bin/sh "${HOME-}/.tool/statusline.sh"; else cat >/dev/null || :; fi"#

    static func fixture(statusLine: String?) -> String {
        let line =
            statusLine.map {
                """
                ,
                  "statusLine": {
                    "type": "command",
                    "command": \(JSONValue.string($0).compactText()),
                    "padding": 0,
                    "refreshInterval": 5
                  }
                """
            } ?? ""
        return """
            {
              "model": "opus",
              "env": {
                "FOO": "1.50"
              }\(line),
              "hooks": {}
            }

            """
    }

    private func makeInstaller(_ text: String?) throws -> (StatusLineInstaller, URL, () -> Void) {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: ".claude/settings.json")
        if let text {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let installer = StatusLineInstaller(settingsURL: url, hookExecutablePath: Self.hookPath)
        return (installer, url, { withExtendedLifetime(directory) {} })
    }

    private func text(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    @Test func wrapThenUnwrapRestoresTheFileByteForByte() throws {
        let original = Self.fixture(statusLine: Self.toolCommand)
        let (installer, url, keep) = try makeInstaller(original)
        defer { keep() }

        try installer.link()
        let wrapped = try JSONValue.parse(Data(try text(url).utf8))
        let command = try #require(wrapped["statusLine"]?["command"]?.stringValue)
        #expect(command.hasPrefix("'\(Self.hookPath)' statusline "))
        #expect(wrapped["statusLine"]?["padding"] == .number("0"))
        #expect(wrapped["statusLine"]?["refreshInterval"] == .number("5"))
        #expect(wrapped["env"]?["FOO"] == .string("1.50"))
        #expect(try installer.status() == .linked)
        #expect(try installer.wrappedCommand() == Self.toolCommand)

        try installer.unlink()
        #expect(try text(url) == original)
        #expect(try installer.status() == .notLinked)
    }

    @Test func missingStatusLineIsAddedThenRemoved() throws {
        let original = Self.fixture(statusLine: nil)
        let (installer, url, keep) = try makeInstaller(original)
        defer { keep() }

        try installer.link()
        let wrapped = try JSONValue.parse(Data(try text(url).utf8))
        #expect(wrapped["statusLine"]?["type"] == .string("command"))
        #expect(
            wrapped["statusLine"]?["command"] == .string("'\(Self.hookPath)' statusline"))
        #expect(try installer.wrappedCommand() == nil)

        try installer.unlink()
        #expect(try text(url) == original)
    }

    @Test func linkIsIdempotentAndBacksUpOnlyRealChanges() throws {
        let (installer, url, keep) = try makeInstaller(Self.fixture(statusLine: "echo hi"))
        defer { keep() }
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        guard case .changed(let backup?) = try installer.link(now: now) else {
            Issue.record("first link must change the file and leave a backup")
            return
        }
        #expect(FileManager.default.fileExists(atPath: backup.path(percentEncoded: false)))
        let once = try text(url)
        #expect(try installer.link(now: now) == .unchanged)
        #expect(try text(url) == once)
        #expect(try installer.wrappedCommand() == "echo hi")
        #expect(try installer.unlink(now: now) != .unchanged)
        #expect(try installer.unlink(now: now) == .unchanged)
    }

    @Test func movedAppIsOutdatedAndRelinkKeepsTheOriginal() throws {
        let (installer, url, keep) = try makeInstaller(Self.fixture(statusLine: "echo hi"))
        defer { keep() }
        try installer.link()
        let moved = StatusLineInstaller(
            settingsURL: url,
            hookExecutablePath: "/Users/me/Apps/TopNoty.app/Contents/MacOS/topnoty-hook")

        #expect(try moved.status() == .outdated)
        try moved.link()
        #expect(try moved.status() == .linked)
        #expect(try moved.wrappedCommand() == "echo hi")
        try moved.unlink()
        #expect(try text(url) == Self.fixture(statusLine: "echo hi"))
    }

    @Test func someoneElsesStatusLineIsNotOurs() throws {
        let commands = [
            "topnoty-hook statusline", "'/x/my-topnoty-hook' statusline", "echo statusline",
            "'/x/topnoty-hook' statusline !!!", "'/x/topnoty-hook' statuslines",
        ]
        for command in commands {
            let settings = JSONValue.object([
                "statusLine": .object(["type": .string("command"), "command": .string(command)])
            ])
            let expected: StatusLineLink =
                command == "topnoty-hook statusline" ? .outdated : .notLinked
            #expect(
                StatusLineSettingsEditor.link(in: settings, executablePath: Self.hookPath)
                    == expected, "\(command)")
            if expected == .notLinked {
                #expect(try StatusLineSettingsEditor.unwrapping(settings) == settings)
            }
        }
    }

    @Test func missingFileIsNotLinkedAndUnlinkWritesNothing() throws {
        let (installer, url, keep) = try makeInstaller(nil)
        defer { keep() }
        #expect(try installer.status() == .notLinked)
        #expect(try installer.unlink() == .unchanged)
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    @Test func oddStatusLineShapeIsRefusedWithoutWriting() throws {
        let original = "{\n  \"statusLine\": \"echo hi\"\n}\n"
        let (installer, url, keep) = try makeInstaller(original)
        defer { keep() }
        #expect(throws: HookSettingsError.self) { try installer.link() }
        #expect(try text(url) == original)
    }
}
