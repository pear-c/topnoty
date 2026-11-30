import CoreGraphics
import TopNotyCore

public struct ScreenMetrics: Equatable, Sendable {
    public let frame: CGRect
    public let safeAreaTop: CGFloat
    public let auxiliaryLeftWidth: CGFloat?
    public let auxiliaryRightWidth: CGFloat?

    public init(
        frame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryLeftWidth: CGFloat?,
        auxiliaryRightWidth: CGFloat?
    ) {
        self.frame = frame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryLeftWidth = auxiliaryLeftWidth
        self.auxiliaryRightWidth = auxiliaryRightWidth
    }
}

public enum NotchShapeKind: Equatable, Sendable {
    case idle
    case live
    case expanded
}

public struct NotchGeometry: Equatable, Sendable {
    public let hasHardwareNotch: Bool
    public let collapsedSize: CGSize
    public let centerX: CGFloat
    public let screenTop: CGFloat

    public var barHeight: CGFloat { collapsedSize.height }

    public var expandedSize: CGSize { NotchMetrics.expandedSize(barHeight: barHeight) }

    public func size(for kind: NotchShapeKind) -> CGSize {
        switch kind {
        case .idle:
            collapsedSize
        case .live:
            CGSize(
                width: collapsedSize.width + NotchMetrics.liveActivityExtraWidth,
                height: barHeight
            )
        case .expanded:
            expandedSize
        }
    }

    public func bottomRadius(for kind: NotchShapeKind) -> CGFloat {
        switch kind {
        case .expanded:
            NotchMetrics.expandedBottomRadius
        case .idle, .live:
            hasHardwareNotch
                ? NotchMetrics.collapsedBottomRadius : NotchMetrics.virtualNotchBottomRadius
        }
    }

    /// Largest shape plus ears; rounded outward since the window server snaps origins to whole points.
    public var panelFrame: CGRect {
        let width = expandedSize.width + NotchMetrics.earRadius * 2
        let height = expandedSize.height
        return CGRect(x: centerX - width / 2, y: screenTop - height, width: width, height: height)
            .integral
    }

    /// The shape body in screen coordinates, ears excluded.
    public func visibleRect(for kind: NotchShapeKind) -> CGRect {
        let size = size(for: kind)
        return CGRect(
            x: centerX - size.width / 2,
            y: screenTop - size.height,
            width: size.width,
            height: size.height
        )
    }
}

public enum ScreenGeometry {
    public static func hasHardwareNotch(_ metrics: ScreenMetrics) -> Bool {
        metrics.safeAreaTop > 0
    }

    public static func notchGeometry(for metrics: ScreenMetrics) -> NotchGeometry {
        if let hardware = hardwareNotch(metrics) {
            return hardware
        }
        return NotchGeometry(
            hasHardwareNotch: false,
            collapsedSize: NotchMetrics.virtualNotchSize,
            centerX: metrics.frame.midX,
            screenTop: metrics.frame.maxY
        )
    }

    /// Edges are inclusive: the pointer pinned to the top edge reports `y == maxY`.
    public static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY
            && point.y <= rect.maxY
    }

    private static func hardwareNotch(_ metrics: ScreenMetrics) -> NotchGeometry? {
        guard hasHardwareNotch(metrics),
            let left = metrics.auxiliaryLeftWidth,
            let right = metrics.auxiliaryRightWidth
        else { return nil }
        let width = metrics.frame.width - left - right
        guard width > 0 else { return nil }
        return NotchGeometry(
            hasHardwareNotch: true,
            collapsedSize: CGSize(width: width, height: metrics.safeAreaTop),
            centerX: metrics.frame.minX + left + width / 2,
            screenTop: metrics.frame.maxY
        )
    }
}
