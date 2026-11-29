import AppKit
import SwiftUI

/// Behind-window blur, used for glass on macOS versions before Liquid Glass.
struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

extension View {
    /// Liquid Glass in a shape on macOS 26 and later; a frosted behind-window blur on
    /// earlier versions. `clear` is the more transparent variant.
    ///
    /// The Liquid Glass API needs the macOS 26 SDK (Xcode 26, Swift 6.2); with older
    /// toolchains Brim builds the frosted fallback only.
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S, clear: Bool = false, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            self.glassEffect(Self.glass(clear: clear, tint: tint, interactive: interactive), in: shape)
        } else {
            frostedGlass(in: shape, clear: clear, tint: tint)
        }
        #else
        frostedGlass(in: shape, clear: clear, tint: tint)
        #endif
    }

    private func frostedGlass<S: Shape>(in shape: S, clear: Bool, tint: Color?) -> some View {
        background {
            ZStack {
                VisualEffectBlur(material: clear ? .underWindowBackground : .hudWindow)
                if let tint { tint.opacity(0.25) }
            }
            .clipShape(shape)
        }
    }

    #if compiler(>=6.2)
    @available(macOS 26, *)
    private static func glass(clear: Bool, tint: Color?, interactive: Bool) -> Glass {
        var glass: Glass = clear ? .clear : .regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
    #endif
}

/// What fills the notch shape: solid black, or Liquid Glass with a dark tint so white
/// text stays legible over any wallpaper. The closed notch can stay black so it still
/// melts into the camera housing.
struct NotchBackground: View {
    let topRadius: CGFloat
    let bottomRadius: CGFloat

    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
        let material = settings.notchMaterial
        let solid = !material.isGlass || (settings.glassKeepsClosedBlack && model.phase == .closed)
        let tint = material == .clearGlass ? settings.glassTint * 0.55 : settings.glassTint

        ZStack {
            if material.isGlass {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .liquidGlass(in: shape, clear: material == .clearGlass)
                shape.fill(Color.black.opacity(solid ? 1 : tint))
                if settings.glassRim, !solid {
                    // A thin rim of light along the lower edge, like light catching glass.
                    shape
                        .stroke(
                            LinearGradient(
                                stops: [
                                    .init(color: .white.opacity(0), location: 0),
                                    .init(color: .white.opacity(0.08), location: 0.45),
                                    .init(color: .white.opacity(0.32), location: 1),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                        .transition(.opacity)
                }
            } else {
                Color.black
            }
        }
        .animation(Motion.animation(.peek, settings), value: solid)
        .animation(.easeInOut(duration: 0.3), value: material)
        .allowsHitTesting(false)
    }
}
