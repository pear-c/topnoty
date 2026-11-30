import SwiftUI

extension Color {
    public init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension AccentChoice {
    public var color: Color { Color(hex: UInt32(rawValue, radix: 16) ?? 0) }
}

public enum NotchColor {
    public static let background = Color(hex: 0x000000)
    public static let surface1 = Color(hex: 0x1C1C1E)
    public static let surface2 = Color(hex: 0x2C2C2E)
    public static let border = Color(hex: 0x48484A)
    public static let text1 = Color(hex: 0xFFFFFF)
    public static let text2 = Color(hex: 0xA1A1A6)
    public static let text3 = Color(hex: 0x8E8E93)
    public static let onAccent = Color(hex: 0x111111)
    public static let defaultAccent = AccentChoice.lime
}

public enum NotchMetrics {
    public static let virtualNotchSize = CGSize(width: 160, height: 24)
    public static let liveActivityExtraWidth: CGFloat = 116
    public static let expandedWidth: CGFloat = 620
    public static let expandedExtraHeight: CGFloat = 188
    public static let collapsedBottomRadius: CGFloat = 10
    public static let virtualNotchBottomRadius: CGFloat = 8
    public static let expandedBottomRadius: CGFloat = 24
    public static let earRadius: CGFloat = 8
    public static let panelSize = CGSize(width: 580, height: 168)
    public static let panelInsetTop: CGFloat = 6
    public static let panelInsetHorizontal: CGFloat = 20
    public static let panelInsetBottom: CGFloat = 14
    public static let controlHeight: CGFloat = 22
    public static let liveLeadingSize = CGSize(width: 20, height: 20)
    public static let liveTrailingMaxHeight: CGFloat = 18
    public static let ringHeight: CGFloat = 2

    public static func expandedSize(barHeight: CGFloat) -> CGSize {
        CGSize(width: expandedWidth, height: barHeight + expandedExtraHeight)
    }
}

public enum NotchTiming {
    public static let resizeResponse = 0.34
    public static let resizeDampingFraction = 0.82
    public static let expandedContentDelay = 0.09
    public static let expandedContentFade = 0.24
    public static let collapsedContentFade = 0.2
    public static let hoverExpandDelay = 0.08
    public static let hoverCollapseDelay = 0.26
    public static let equalizerPeriod = 0.9
    public static let badgeBlinkPeriod = 1.6
}
