import AppKit
import Foundation
import SwiftUI
import Testing
import TopNotyCore

@testable import TopNoty

/// Draws the section through `NSHostingView.cacheDisplay` so the AppKit-backed segmented
/// pickers render too; no window is shown. `TOPNOTY_SNAPSHOT_DIR=<dir>` saves the PNG.
@MainActor
@Suite struct SystemAlertSectionTests {
    @Test func rendersOffscreenAndResetRestoresStandard() throws {
        let suite = "topnoty.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = TopNotySettings(defaults: defaults)
        settings.cpuAlert = .atLeast90
        let size = CGSize(width: 520, height: 186)
        let host = NSHostingView(
            rootView: SystemAlertSection(settings: settings)
                .frame(width: size.width, height: size.height)
                .background(SettingsStyle.background)
                .environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)

        #expect(bitmap.size == size)
        if let directory = ProcessInfo.processInfo.environment["TOPNOTY_SNAPSHOT_DIR"] {
            let url = URL(fileURLWithPath: directory).appending(path: "settings-system.png")
            try bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }

        settings.resetSystemAlerts()
        #expect(settings.cpuAlert == .standard)
    }

    @Test func settingsWindowFitsTheSystemSection() {
        #expect(SettingsStyle.windowSize == CGSize(width: 560, height: 800))
    }
}
