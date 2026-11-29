import AppKit
import SwiftUI

/// Every animation in the notch comes from here, so the whole app moves with one
/// consistent physical feel. Springs are tuned per motion profile; the user's speed
/// multiplier and the system Reduce Motion setting apply on top.
@MainActor
enum Motion {
    enum Kind {
        /// The notch expanding into the full panel.
        case open
        /// The panel collapsing back into the notch. Slightly quicker and more damped
        /// than opening, so closing feels decisive.
        case close
        /// Hover peeks, live activities appearing and resizing.
        case peek
        /// Content inside the panel: tab switches, overlays, cards.
        case content
        /// Small controls: button presses, toggles, progress.
        case micro
    }

    static func animation(_ kind: Kind, _ settings: AppSettings) -> Animation {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return .easeInOut(duration: kind == .micro ? 0.12 : 0.2)
        }
        return spring(kind, settings.motionProfile).speed(max(0.25, settings.animationSpeed))
    }

    private static func spring(_ kind: Kind, _ profile: MotionProfile) -> Animation {
        // (response, damping) pairs. Response is the period of the spring in seconds.
        let tuning: (Double, Double)
        switch (profile, kind) {
        case (.snappy, .open): tuning = (0.34, 0.80)
        case (.snappy, .close): tuning = (0.28, 0.90)
        case (.snappy, .peek): tuning = (0.26, 0.74)
        case (.snappy, .content): tuning = (0.28, 0.86)
        case (.calm, .open): tuning = (0.46, 0.86)
        case (.calm, .close): tuning = (0.36, 0.94)
        case (.calm, .peek): tuning = (0.34, 0.78)
        case (.calm, .content): tuning = (0.36, 0.90)
        case (.bouncy, .open): tuning = (0.50, 0.66)
        case (.bouncy, .close): tuning = (0.40, 0.80)
        case (.bouncy, .peek): tuning = (0.36, 0.60)
        case (.bouncy, .content): tuning = (0.40, 0.76)
        case (.gentle, .open): tuning = (0.62, 0.92)
        case (.gentle, .close): tuning = (0.50, 0.97)
        case (.gentle, .peek): tuning = (0.44, 0.86)
        case (.gentle, .content): tuning = (0.48, 0.94)
        case (_, .micro): tuning = (0.22, 0.70)
        }
        return .spring(response: tuning.0, dampingFraction: tuning.1, blendDuration: 0.1)
    }
}

// MARK: - Transitions

/// Offset, scale, blur and fade in one modifier, so transitions read as one motion
/// instead of several layered effects.
struct SoftAppear: ViewModifier {
    var offset: CGSize = .zero
    var scale: CGFloat = 1
    var blur: CGFloat = 0
    var opacity: Double = 1
    var anchor: UnitPoint = .center

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: anchor)
            .offset(offset)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

extension AnyTransition {
    /// Content blooming out of the notch when it opens.
    static var notchContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: SoftAppear(offset: CGSize(width: 0, height: -14), scale: 0.9, blur: 10, opacity: 0, anchor: .top),
                identity: SoftAppear(anchor: .top)
            ),
            removal: .modifier(
                active: SoftAppear(offset: CGSize(width: 0, height: -8), scale: 0.94, blur: 8, opacity: 0, anchor: .top),
                identity: SoftAppear(anchor: .top)
            )
        )
    }

    /// Live-activity content swapping inside the closed notch.
    static var activitySwap: AnyTransition {
        .modifier(
            active: SoftAppear(scale: 0.7, blur: 6, opacity: 0),
            identity: SoftAppear()
        )
    }

    /// A tab sliding in from the side it was chosen from.
    static func tabSlide(direction: CGFloat) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: SoftAppear(offset: CGSize(width: 26 * direction, height: 0), scale: 0.98, blur: 6, opacity: 0),
                identity: SoftAppear()
            ),
            removal: .modifier(
                active: SoftAppear(scale: 0.97, blur: 6, opacity: 0),
                identity: SoftAppear()
            )
        )
    }

    /// Menus and flyouts growing from their anchor.
    static func popover(from anchor: UnitPoint) -> AnyTransition {
        .modifier(
            active: SoftAppear(scale: 0.86, blur: 4, opacity: 0, anchor: anchor),
            identity: SoftAppear(anchor: anchor)
        )
    }
}
