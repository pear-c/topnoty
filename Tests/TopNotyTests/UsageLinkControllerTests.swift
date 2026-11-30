import AppKit
import ClaudeBridge
import Foundation
import SwiftUI
import Testing
import TopNotyCore

@testable import TopNoty

/// Every test edits a settings file inside its own temp directory, never ~/.claude (I3).
@MainActor
@Suite struct UsageLinkControllerTests {
    static let original = """
        {
          "statusLine": {
            "type": "command",
            "command": "echo hi"
          }
        }

        """

    @MainActor
    private final class Fixture {
        let directory: TemporaryDirectory
        let settingsURL: URL
        let settings: TopNotySettings
        let controller: UsageLinkController
        let suite = "topnoty.usage.tests.\(UUID().uuidString)"
        var reportedBroken: [Bool] = []

        init(settingsText: String? = UsageLinkControllerTests.original, quarantined: Bool = false)
            throws
        {
            directory = try TemporaryDirectory()
            settingsURL = directory.url.appending(
                path: ".claude/settings.json", directoryHint: .notDirectory)
            if let settingsText {
                _ = try directory.file(".claude/settings.json", contents: settingsText)
            }
            let hookURL = try directory.file(
                "TopNoty.app/Contents/MacOS/topnoty-hook", executable: true)
            if quarantined { try setQuarantine(on: hookURL) }
            settings = TopNotySettings(defaults: try #require(UserDefaults(suiteName: suite)))
            var report: (Bool) -> Void = { _ in }
            controller = UsageLinkController(
                settings: settings, settingsURL: settingsURL, executableURL: hookURL,
                appURL: hookURL.deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent(),
                reportBroken: { report($0) })
            report = { [unowned self] in self.reportedBroken.append($0) }
        }

        func text() throws -> String {
            try String(contentsOf: settingsURL, encoding: .utf8)
        }

        func cleanUp() {
            UserDefaults().removePersistentDomain(forName: suite)
            directory.cleanUp()
        }
    }

    @Test func toggleOnThenOffRestoresTheFile() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        fixture.controller.refresh()
        #expect(fixture.controller.status == .notLinked)
        #expect(!fixture.controller.wantsLinked)

        fixture.controller.wantsLinked = true

        #expect(fixture.controller.status == .linked)
        #expect(fixture.controller.wrappedCommand == "echo hi")
        #expect(fixture.settings.showsUsageLimits)
        #expect(fixture.controller.notice?.contains("settings.json.topnoty-backup-") == true)
        #expect(try fixture.text().contains("statusline"))

        fixture.controller.wantsLinked = false

        #expect(fixture.controller.status == .notLinked)
        #expect(!fixture.settings.showsUsageLimits)
        #expect(try fixture.text() == Self.original)
        #expect(fixture.reportedBroken.allSatisfy { !$0 })
    }

    @Test func wrapperReplacedElsewhereNeedsRelinkAndIsNeverRelinkedAutomatically() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        fixture.controller.link()
        let replaced = Self.original.replacingOccurrences(of: "echo hi", with: "echo tool")
        _ = try fixture.directory.file(".claude/settings.json", contents: replaced)

        fixture.controller.refresh()

        #expect(fixture.controller.status == .needsRelink)
        #expect(fixture.controller.wantsLinked)
        #expect(fixture.reportedBroken.last == true)
        #expect(try fixture.text() == replaced)

        fixture.controller.link()

        #expect(fixture.controller.status == .linked)
        #expect(fixture.controller.wrappedCommand == "echo tool")
        #expect(fixture.reportedBroken.last == false)
    }

    @Test func quarantinedAppDoesNotLink() throws {
        let fixture = try Fixture(quarantined: true)
        defer { fixture.cleanUp() }

        fixture.controller.link()

        #expect(fixture.controller.status == .notLinked)
        #expect(fixture.controller.notice?.contains("xattr") == true)
        #expect(try fixture.text() == Self.original)
    }

    @Test func unreadableSettingsAreReported() throws {
        let fixture = try Fixture(settingsText: "{ not json")
        defer { fixture.cleanUp() }

        fixture.controller.refresh()

        guard case .unreadable = fixture.controller.status else {
            Issue.record("expected unreadable, got \(fixture.controller.status)")
            return
        }
        #expect(!fixture.controller.wantsLinked)
    }

    @Test(arguments: [
        (StatusLineLink.linked, false, UsageLinkController.Status.linked),
        (.outdated, false, .needsRelink),
        (.notLinked, true, .needsRelink),
        (.notLinked, false, .notLinked),
    ])
    func statusFromLinkAndWish(
        link: StatusLineLink, wanted: Bool, expected: UsageLinkController.Status
    ) {
        #expect(UsageLinkController.status(link: link, wanted: wanted) == expected)
    }
}

/// Draws the row through `NSHostingView.cacheDisplay` so the AppKit checkbox renders too; no
/// window is shown. `TOPNOTY_SNAPSHOT_DIR=<dir>` saves the PNGs.
@MainActor
@Suite struct UsageLinkRowSnapshotTests {
    @Test(arguments: [false, true])
    func rowRendersOffscreen(linked: Bool) throws {
        let directory = try TemporaryDirectory()
        defer { directory.cleanUp() }
        let suite = "topnoty.usage.row.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = TopNotySettings(defaults: defaults)
        let settingsURL = try directory.file(
            ".claude/settings.json", contents: UsageLinkControllerTests.original)
        let hookURL = try directory.file(
            "TopNoty.app/Contents/MacOS/topnoty-hook", executable: true)
        let controller = UsageLinkController(
            settings: settings, settingsURL: settingsURL, executableURL: hookURL,
            appURL: directory.url.appending(path: "TopNoty.app"))
        if linked { controller.link() }
        controller.notice = nil
        controller.refresh()
        let size = CGSize(width: 520, height: 120)
        let host = NSHostingView(
            rootView: UsageLinkRow(usageLink: controller)
                .frame(width: size.width, height: size.height, alignment: .top)
                .background(SettingsStyle.card)
                .font(.system(size: 13))
                .foregroundStyle(NotchColor.text1)
                .tint(settings.accent.color)
                .environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)

        #expect(bitmap.size == size)
        if let output = ProcessInfo.processInfo.environment["TOPNOTY_SNAPSHOT_DIR"] {
            let url = URL(fileURLWithPath: output).appending(
                path: "settings-usage-\(linked ? "linked" : "off").png")
            try bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
}
