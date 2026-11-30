import AppKit
import ClaudeProtocol
import Foundation
import SwiftUI
import Testing
import TopNotyCore

@testable import ClaudeBridge

/// Renders the Claude panel with usage offscreen. `CLAUDE_SNAPSHOT_DIR=<dir>` also saves the
/// PNGs for comparison with `docs/mockup/project/Usage.dc.html`.
@MainActor
@Suite struct UsageSnapshotTests {
    private static let scale: CGFloat = 2

    enum Scene: String, CaseIterable, Sendable {
        case data, high, waiting, noSubscription, unlinked
    }

    private static func status(session: String, tokens: Int, five: Double?, seven: Double?)
        -> JSONValue
    {
        let now = Date().timeIntervalSince1970
        var members = [
            JSONMember("session_id", .string(session)),
            JSONMember(
                "context_window",
                .object([
                    "total_input_tokens": .integer(tokens),
                    "context_window_size": .integer(1_000_000),
                    "used_percentage": .integer(tokens / 10_000),
                ])),
        ]
        var windows: [JSONMember] = []
        if let five {
            windows.append(
                JSONMember(
                    "five_hour",
                    .object([
                        "used_percentage": .number(String(five)),
                        "resets_at": .integer(Int(now) + 2 * 3600 + 600),
                    ])))
        }
        if let seven {
            windows.append(
                JSONMember(
                    "seven_day",
                    .object([
                        "used_percentage": .number(String(seven)),
                        "resets_at": .integer(Int(now) + 3 * 86400 + 600),
                    ])))
        }
        if !windows.isEmpty { members.append(JSONMember("rate_limits", .object(windows))) }
        return .object(members)
    }

    private func makeModule(_ scene: Scene) throws -> (ClaudeModule, () -> Void) {
        let suite = "topnoty.usage.snapshot.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let settings = TopNotySettings(defaults: defaults)
        settings.showsUsageLimits = true
        let module = ClaudeModule(settings: settings)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload(session: "s1")))
        module.receive(
            .event(
                payload: Fixture.eventPayload(
                    .stop, session: "s2", cwd: "/Users/me/Developer/dotfiles")))
        let tokens = scene == .high ? 860_000 : 420_000
        switch scene {
        case .data:
            module.receive(
                .status(
                    payload: Self.status(session: "s1", tokens: tokens, five: 23.5, seven: 41.2)))
        case .high:
            module.receive(
                .status(payload: Self.status(session: "s1", tokens: tokens, five: 92, seven: 64)))
        case .waiting:
            break
        case .noSubscription:
            module.receive(
                .status(payload: Self.status(session: "s1", tokens: tokens, five: nil, seven: nil)))
        case .unlinked:
            module.isUsageLinkBroken = true
        }
        return (module, { defaults.removePersistentDomain(forName: suite) })
    }

    @Test(arguments: Scene.allCases)
    func panelRendersAtSpecSize(scene: Scene) throws {
        let (module, cleanUp) = try makeModule(scene)
        defer { cleanUp() }
        let size = NotchMetrics.panelSize
        let renderer = ImageRenderer(
            content: module.makePanel().frame(width: size.width, height: size.height)
                .background(NotchColor.background))
        renderer.scale = Self.scale
        let image = try #require(renderer.cgImage)
        if let directory = ProcessInfo.processInfo.environment["CLAUDE_SNAPSHOT_DIR"] {
            let url = URL(fileURLWithPath: directory).appending(path: "usage-\(scene).png")
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: url)
        }
        #expect(image.width == Int(size.width * Self.scale))
        #expect(image.height == Int(size.height * Self.scale))
    }
}
