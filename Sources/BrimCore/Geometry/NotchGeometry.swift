import CoreGraphics

/// Screen-space maths for a notch that hangs from the top centre of a display.
/// All rects use AppKit's bottom-left origin.
public enum NotchGeometry {
    /// Used on displays without a camera housing.
    public static let fallbackNotchSize = CGSize(width: 190, height: 32)

    /// Size of the camera housing, worked out from the usable menu-bar areas either side
    /// of it. Returns nil for displays without a notch.
    public static func notchSize(
        screenWidth: CGFloat,
        safeAreaTop: CGFloat,
        leftAreaWidth: CGFloat?,
        rightAreaWidth: CGFloat?
    ) -> CGSize? {
        guard safeAreaTop > 0, let left = leftAreaWidth, let right = rightAreaWidth else { return nil }
        let width = screenWidth - left - right
        guard width > 40, width < screenWidth / 2 else { return nil }
        return CGSize(width: width, height: safeAreaTop)
    }

    /// A rect of `size` pinned to the top centre of `screen`, on whole points.
    public static func topCentered(_ size: CGSize, in screen: CGRect) -> CGRect {
        CGRect(
            x: (screen.midX - size.width / 2).rounded(),
            y: screen.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// Expands a shape rect sideways and downwards so the pointer doesn't have to be
    /// pixel-perfect. The top edge stays on the screen edge.
    public static func hitRect(for shape: CGRect, horizontalSlop: CGFloat, bottomSlop: CGFloat) -> CGRect {
        CGRect(
            x: shape.minX - horizontalSlop,
            y: shape.minY - bottomSlop,
            width: shape.width + horizontalSlop * 2,
            height: shape.height + bottomSlop
        )
    }
}
