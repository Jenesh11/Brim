import SwiftUI

/// The notch silhouette: a flat top edge that flares outwards into the menu bar at both
/// top corners, and continuous (squircle-like) rounded bottom corners. Both radii are
/// animatable, so the shape morphs smoothly between the closed and open states.
///
/// The flare means the visible body is `2 × topRadius` narrower than the shape's frame.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let bottom = max(0, min(bottomRadius, (rect.width - top * 2) / 2, rect.height - top))
        // Control-point factor for a continuous corner; 0.552 would be a circular arc.
        let k: CGFloat = 0.45

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Top-left flare.
        path.addCurve(
            to: CGPoint(x: rect.minX + top, y: rect.minY + top),
            control1: CGPoint(x: rect.minX + top * (1 - k), y: rect.minY),
            control2: CGPoint(x: rect.minX + top, y: rect.minY + top * k)
        )
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))

        // Bottom-left corner.
        path.addCurve(
            to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
            control1: CGPoint(x: rect.minX + top, y: rect.maxY - bottom * k),
            control2: CGPoint(x: rect.minX + top + bottom * k, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))

        // Bottom-right corner.
        path.addCurve(
            to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
            control1: CGPoint(x: rect.maxX - top - bottom * k, y: rect.maxY),
            control2: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom * k)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))

        // Top-right flare.
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.maxX - top, y: rect.minY + top * k),
            control2: CGPoint(x: rect.maxX - top * (1 - k), y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}
