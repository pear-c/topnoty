import AppKit
import SwiftUI
import Testing
import TopNotyCore

@testable import NotchShell

/// Renders the real root view offscreen and measures the black notch in the image.
/// `NOTCHSHELL_SNAPSHOT_DIR=<dir>` additionally saves the PNGs for comparison with the mockup.
@MainActor
@Suite struct NotchSnapshotTests {
    enum Scenario: String, CaseIterable, Sendable {
        case idle, playing, approval, drag, expandedPlayer, expandedClaude

        var isExpanded: Bool { self == .expandedPlayer || self == .expandedClaude }
    }

    enum Screen: String, CaseIterable, Sendable {
        case builtin, external

        var metrics: ScreenMetrics {
            switch self {
            case .builtin:
                ScreenMetrics(
                    frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                    safeAreaTop: 32,
                    auxiliaryLeftWidth: 663,
                    auxiliaryRightWidth: 664
                )
            case .external:
                ScreenMetrics(
                    frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                    safeAreaTop: 0,
                    auxiliaryLeftWidth: nil,
                    auxiliaryRightWidth: nil
                )
            }
        }
    }

    /// Body size from UI-SPEC; the drag ring paints the bottom 2 pt in the accent colour.
    private static func expectedBody(_ scenario: Scenario, _ screen: Screen) -> CGSize {
        let (base, bar): (CGFloat, CGFloat) = screen == .builtin ? (185, 32) : (160, 24)
        switch scenario {
        case .idle: return CGSize(width: base, height: bar)
        case .playing, .approval: return CGSize(width: base + 116, height: bar)
        case .drag: return CGSize(width: base + 116, height: bar - 2)
        case .expandedPlayer, .expandedClaude: return CGSize(width: 620, height: bar + 188)
        }
    }

    private static let scale: CGFloat = 2

    @Test(arguments: Screen.allCases, Scenario.allCases)
    func renderedNotchMatchesSpec(screen: Screen, scenario: Scenario) throws {
        let image = try render(scenario, metrics: screen.metrics)
        let measured = try #require(NotchMeasurement(image: image, scale: Self.scale))
        let expected = Self.expectedBody(scenario, screen)
        let panelWidth = ScreenGeometry.notchGeometry(for: screen.metrics).panelFrame.width

        #expect(measured.bodyWidth == expected.width)
        #expect(measured.centerHeight == expected.height)
        #expect(measured.centerX == panelWidth / 2)
        #expect(measured.topRowWidth > expected.width + NotchMetrics.earRadius)
        #expect(measured.hasAccentRing == (scenario == .drag))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["NOTCHSHELL_SNAPSHOT_DIR"] != nil))
    func writeSnapshots() throws {
        let directory = try #require(ProcessInfo.processInfo.environment["NOTCHSHELL_SNAPSHOT_DIR"])
        try FileManager.default.createDirectory(
            atPath: directory,
            withIntermediateDirectories: true
        )
        for screen in Screen.allCases {
            for scenario in Scenario.allCases {
                let image = try render(scenario, metrics: screen.metrics)
                let data = try #require(
                    NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                )
                let url = URL(fileURLWithPath: directory)
                    .appendingPathComponent("\(screen.rawValue)-\(scenario.rawValue).png")
                try data.write(to: url)
            }
        }
    }

    private func render(_ scenario: Scenario, metrics: ScreenMetrics) throws -> CGImage {
        let settings = try makeTestSettings(trigger: .click)
        let geometry = ScreenGeometry.notchGeometry(for: metrics)
        let modules = SnapshotFakes.modules(for: scenario.rawValue, accent: settings.accent.color)
        let model = NotchScreenModel(
            geometry: geometry,
            modules: modules,
            settings: settings,
            openSettings: {},
            scheduler: ManualClock().scheduler
        )
        if scenario.isExpanded {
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
        renderer.scale = Self.scale
        return try #require(renderer.cgImage)
    }
}

/// Black-pixel extents of the rendered notch, in points.
private struct NotchMeasurement {
    let bodyWidth: CGFloat
    let topRowWidth: CGFloat
    let centerX: CGFloat
    let centerHeight: CGFloat
    let hasAccentRing: Bool

    init?(image: CGImage, scale: CGFloat) {
        guard let pixels = RGBAPixels(image) else { return nil }
        let bodyRow = Int(10 * scale)
        guard let body = pixels.blackRun(row: bodyRow), let top = pixels.blackRun(row: 0)
        else { return nil }
        let column = pixels.width / 2
        let blackRows = (0..<pixels.height).filter { pixels.isBlack(x: column, y: $0) }
        guard let lastBlack = blackRows.last else { return nil }
        bodyWidth = CGFloat(body.count) / scale
        topRowWidth = CGFloat(top.count) / scale
        centerX = CGFloat(body.lowerBound + body.upperBound) / 2 / scale
        centerHeight = CGFloat(lastBlack + 1) / scale
        hasAccentRing = pixels.isAccent(x: column, y: lastBlack + 1)
    }
}

private struct RGBAPixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init?(_ image: CGImage) {
        let (width, height) = (image.width, image.height)
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard
                let context = CGContext(
                    data: raw.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.width = width
        self.height = height
        bytes = buffer
    }

    private func rgb(x: Int, y: Int) -> (Int, Int, Int)? {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
        let index = (y * width + x) * 4
        return (Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]))
    }

    func isBlack(x: Int, y: Int) -> Bool {
        guard let (red, green, blue) = rgb(x: x, y: y) else { return false }
        return max(red, green, blue) < 6
    }

    func isAccent(x: Int, y: Int) -> Bool {
        guard let (red, green, blue) = rgb(x: x, y: y) else { return false }
        return green > 180 && blue < 120 && red > 140
    }

    /// Half-open pixel range from the first to the last black pixel in a row.
    func blackRun(row: Int) -> Range<Int>? {
        let black = (0..<width).filter { isBlack(x: $0, y: row) }
        guard let first = black.first, let last = black.last else { return nil }
        return first..<(last + 1)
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
