import AppKit
import Foundation
import SwiftUI
import Testing
import TopNotyCore

@testable import SystemStats

/// Renders the panel and collapsed alerts offscreen. `SYSTEMSTATS_SNAPSHOT_DIR=<dir>` also
/// saves the PNGs for comparison with `docs/mockup/project/PanelSystem.dc.html`.
@MainActor
@Suite struct SystemSnapshotTests {
    private static let scale: CGFloat = 2

    private func makeModule(alert: Bool) throws -> (SystemModule, UserDefaults, String) {
        let suite = "topnoty.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let sampler = ScriptedSampler()
        let clock = ManualClock()
        let module = SystemModule(
            settings: TopNotySettings(defaults: defaults), sampler: sampler,
            clock: { clock.time }, sleep: { _ in })
        var user: UInt32 = 0
        var idle: UInt32 = 0
        var received: UInt32 = 0
        for step in 0..<35 {
            let busy = UInt32(alert ? 85 + step % 8 : 30 + (step * 7) % 25)
            user &+= busy
            idle &+= 100 - busy
            received &+= UInt32(200_000 + (step * 97_000) % 900_000)
            sampler.set(
                Fixture.raw(
                    cpu: Fixture.ticks(user: user, system: 0, idle: idle),
                    pressure: alert ? .warning : .normal,
                    battery: Fixture.battery(alert ? 18 : 76),
                    network: NetworkCounters(interfaces: [
                        "en0": InterfaceBytes(received: received, sent: received / 7)
                    ])))
            _ = module.tick()
            clock.advance(1)
        }
        return (module, defaults, suite)
    }

    private func render(_ view: some View, size: CGSize, name: String) throws -> CGImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = Self.scale
        let image = try #require(renderer.cgImage)
        if let directory = ProcessInfo.processInfo.environment["SYSTEMSTATS_SNAPSHOT_DIR"] {
            let url = URL(fileURLWithPath: directory).appending(path: "\(name).png")
            let bitmap = NSBitmapImageRep(cgImage: image)
            try bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
        return image
    }

    @Test(arguments: [false, true])
    func panelRendersAtSpecSize(alert: Bool) throws {
        let (module, defaults, suite) = try makeModule(alert: alert)
        defer { defaults.removePersistentDomain(forName: suite) }

        let image = try render(
            module.makePanel(), size: NotchMetrics.panelSize,
            name: alert ? "panel-alert" : "panel-normal")

        #expect(image.width == Int(NotchMetrics.panelSize.width * Self.scale))
        #expect(image.height == Int(NotchMetrics.panelSize.height * Self.scale))
        #expect(module.snapshot.cpuHistory.values.count == SampleHistory.defaultCapacity)
        #expect(module.activeAlerts == (alert ? [.battery, .memory, .cpu] : []))
    }

    @Test(arguments: SystemAlert.allCases)
    func collapsedAlertRenders(alert: SystemAlert) throws {
        let (module, defaults, suite) = try makeModule(alert: true)
        defer { defaults.removePersistentDomain(forName: suite) }
        let accent = module.settings.accent.color
        let collapsed = HStack {
            SystemAlertChip(alert: alert, snapshot: module.snapshot, accent: accent)
            Spacer()
            SystemAlertTrailing(alert: alert, snapshot: module.snapshot, accent: accent)
        }
        .padding(.horizontal, 12)
        .background(NotchColor.background)

        let image = try render(
            collapsed, size: CGSize(width: 301, height: 32), name: "live-\(alert)")

        #expect(image.width == 602)
    }
}
