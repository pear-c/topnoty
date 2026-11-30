import SwiftUI

/// Notch body with concave "ears" flaring into the menu bar on both top corners.
/// The rect includes the ears, so the body is `rect.width - 2 * earRadius` wide.
struct NotchShape: Shape {
    let earRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let ear = min(earRadius, rect.width / 2, rect.height)
        let left = rect.minX + ear
        let right = rect.maxX - ear
        let bottom = rect.maxY
        let radius = max(0, min(bottomRadius, (right - left) / 2, rect.height - ear))

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addArc(
            tangent1End: CGPoint(x: right, y: rect.minY),
            tangent2End: CGPoint(x: right, y: rect.minY + ear),
            radius: ear
        )
        path.addLine(to: CGPoint(x: right, y: bottom - radius))
        path.addArc(
            tangent1End: CGPoint(x: right, y: bottom),
            tangent2End: CGPoint(x: right - radius, y: bottom),
            radius: radius
        )
        path.addLine(to: CGPoint(x: left + radius, y: bottom))
        path.addArc(
            tangent1End: CGPoint(x: left, y: bottom),
            tangent2End: CGPoint(x: left, y: bottom - radius),
            radius: radius
        )
        path.addLine(to: CGPoint(x: left, y: rect.minY + ear))
        path.addArc(
            tangent1End: CGPoint(x: left, y: rect.minY),
            tangent2End: CGPoint(x: rect.minX, y: rect.minY),
            radius: ear
        )
        path.closeSubpath()
        return path
    }
}
