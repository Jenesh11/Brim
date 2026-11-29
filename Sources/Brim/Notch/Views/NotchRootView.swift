import SwiftUI

/// The black notch shape and whatever it holds — the closed notch with its live
/// activities, the hover mini player, or the full panel. Size, corner radii and content
/// all animate together on the motion springs, so the notch reads as one object.
struct NotchRootView: View {
    @Environment(NotchModel.self) private var model
    @Environment(ActivityCenter.self) private var activities
    @Environment(AppSettings.self) private var settings
    @Namespace private var namespace

    var body: some View {
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)
        let size = model.shapeSize

        ZStack(alignment: .top) {
            switch model.phase {
            case .open:
                OpenNotchView()
                    .frame(width: model.openBodySize.width, height: model.openBodySize.height)
                    .transition(.notchContent)
            case .peek:
                MiniPlayerView()
                    .frame(width: model.peekBodySize.width, height: model.peekBodySize.height)
                    .transition(.notchContent)
            case .closed:
                ClosedNotchView()
                    .frame(width: model.bodySize.width, height: model.bodySize.height)
                    .transition(.notchContent)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background { NotchBackground(topRadius: model.topRadius, bottomRadius: model.bottomRadius) }
        .clipShape(shape)
        .contentShape(shape)
        .shadow(
            color: .black.opacity(model.isExpanded && settings.showShadow ? (settings.notchMaterial.isGlass ? 0.3 : 0.55) : 0),
            radius: model.isExpanded ? 18 : 0,
            y: model.isExpanded ? 8 : 0
        )
        .opacity(model.isVisible ? 1 : 0)
        .environment(\.notchNamespace, namespace)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Motion.animation(.peek, settings), value: activities.current)
        .environment(\.colorScheme, .dark)
    }
}
