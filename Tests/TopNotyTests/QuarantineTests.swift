import Foundation
import Testing

@testable import TopNoty

@Suite struct QuarantineTests {
    @Test func plainFileIsNotQuarantined() throws {
        let directory = try TemporaryDirectory()
        defer { directory.cleanUp() }
        let file = try directory.file("topnoty-hook", executable: true)

        #expect(!Quarantine.isQuarantined(file))
        #expect(Quarantine.firstQuarantined(in: [directory.url, file]) == nil)
    }

    @Test func quarantinedFileIsDetected() throws {
        let directory = try TemporaryDirectory()
        defer { directory.cleanUp() }
        let file = try directory.file("topnoty-hook", executable: true)
        try setQuarantine(on: file)

        #expect(Quarantine.isQuarantined(file))
        #expect(Quarantine.firstQuarantined(in: [directory.url, file]) == file)
    }

    @Test func quarantinedBundleDirectoryIsDetected() throws {
        let directory = try TemporaryDirectory()
        defer { directory.cleanUp() }
        let app = directory.url.appending(path: "TopNoty.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try setQuarantine(on: app)

        #expect(Quarantine.firstQuarantined(in: [app]) == app)
    }

    @Test func missingFileIsNotQuarantined() {
        let missing = URL(fileURLWithPath: "/nonexistent/topnoty-\(UUID().uuidString)")

        #expect(!Quarantine.isQuarantined(missing))
    }

    @Test func removalCommandQuotesPath() {
        let app = URL(fileURLWithPath: "/Users/me/Downloads/Top \"Noty\".app")

        #expect(
            Quarantine.removalCommand(for: app)
                == #"xattr -dr com.apple.quarantine "/Users/me/Downloads/Top \"Noty\".app""#
        )
    }
}
