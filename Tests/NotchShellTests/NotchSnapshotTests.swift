import AppKit
import SwiftUI
import Testing
import TopNotyCore

@testable import NotchShell

/// Renders the real root view offscreen for side-by-side comparison with the mockup.
/// Runs only with `NOTCHSHELL_SNAPSHOT_DIR=<dir> scripts/test.sh --filter NotchSnapshotTests`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["NOTCHSHELL_SNAPSHOT_DIR"] != nil))
struct NotchSnapshotTests {
    private enum Scenario: String, CaseIterable {
        case idle, playing, approval, drag, expandedPlayer, expandedClaude
    }

    private static let screens: [(name: String, metrics: ScreenMetrics)] = [
        (
            "builtin",
            ScreenMetrics(
                frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                safeAreaTop: 32,
                auxiliaryLeftWidth: 663,
                auxiliaryRightWidth: 664
            )
        ),
        (
            "external",
            ScreenMetrics(
                frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                safeAreaTop: 0,
                auxiliaryLeftWidth: nil,
                auxiliaryRightWidth: nil
            )
        ),
    ]

    @Test func renderAllScenarios() throws {
        let directory = try #require(ProcessInfo.processInfo.environment["NOTCHSHELL_SNAPSHOT_DIR"])
        try FileManager.default.createDirectory(
            atPath: directory,
            withIntermediateDirectories: true
        )
        for screen in Self.screens {
            for scenario in Scenario.allCases {
                let url = URL(fileURLWithPath: directory)
                    .appendingPathComponent("\(screen.name)-\(scenario.rawValue).png")
                try render(scenario, metrics: screen.metrics, to: url)
            }
        }
    }

    private func render(_ scenario: Scenario, metrics: ScreenMetrics, to url: URL) throws {
        let settings = try makeTestSettings(trigger: .click)
        let geometry = ScreenGeometry.notchGeometry(for: metrics)
        let modules = SnapshotFakes.modules(for: scenario.rawValue, accent: settings.accent.color)
        let model = NotchScreenModel(
            geometry: geometry,
            modules: modules,
            settings: settings,
            openSettings: {}
        )
        if scenario == .expandedPlayer || scenario == .expandedClaude {
            model.send(.clicked)
        }
        let frame = geometry.panelFrame
        let stage = ZStack(alignment: .top) {
            Color(hex: 0x3A4656)
            Color(hex: 0x2A333F).frame(height: geometry.barHeight)
            NotchRootView(model: model)
        }
        .frame(width: frame.width, height: frame.height)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: stage)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let data = try #require(
            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        )
        try data.write(to: url)
    }
}

@MainActor
private enum SnapshotFakes {
    static func modules(for scenario: String, accent: Color) -> [StubModule] {
        let modules = StubModule.trio()
        for module in modules { module.panel = panel(title: module.title) }
        let (player, tray, claude) = (modules[0], modules[1], modules[2])
        switch scenario {
        case "playing", "expandedPlayer":
            player.goLive(
                priority: LiveActivityPriority.nowPlaying,
                leading: chip("music.note", accent),
                trailing: AnyView(equalizer(accent))
            )
        case "approval", "expandedClaude":
            player.goLive(
                priority: LiveActivityPriority.nowPlaying,
                leading: chip("music.note", accent),
                trailing: AnyView(equalizer(accent))
            )
            claude.hasBadge = true
            claude.goLive(
                priority: LiveActivityPriority.claudeApproval,
                leading: chip("apple.terminal", accent),
                trailing: AnyView(pill(accent))
            )
        case "drag":
            tray.goLive(
                priority: LiveActivityPriority.trayDrag,
                leading: chip("tray", accent),
                trailing: AnyView(
                    Text("놓기").font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
                ),
                ring: true
            )
        default:
            break
        }
        return modules
    }

    static func chip(_ symbol: String, _ accent: Color) -> AnyView {
        AnyView(
            RoundedRectangle(cornerRadius: 6)
                .fill(NotchColor.surface1)
                .overlay(Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(accent))
        )
    }

    static func equalizer(_ accent: Color) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach([8, 14, 6, 11], id: \.self) { height in
                RoundedRectangle(cornerRadius: 2).fill(accent).frame(
                    width: 3, height: CGFloat(height))
            }
        }
        .frame(height: 14, alignment: .bottom)
    }

    static func pill(_ accent: Color) -> some View {
        Text("승인 1")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(NotchColor.onAccent)
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(Capsule().fill(accent))
    }

    static func panel(title: String) -> AnyView {
        AnyView(
            RoundedRectangle(cornerRadius: 16)
                .fill(NotchColor.surface1)
                .overlay(
                    Text("\(title) 패널 580 × 168")
                        .font(.system(size: 13))
                        .foregroundStyle(NotchColor.text2)
                )
        )
    }
}
