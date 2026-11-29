import AppKit
import SwiftUI

// MARK: - Buttons

/// Springy press feedback for every tappable thing in the notch.
struct PressableStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

/// A round icon button with a hover highlight.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 13
    var diameter: CGFloat = 26
    var tint: Color = Theme.primary
    var isActive = false
    var activeTint: Color = Theme.accent
    var help: String?
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isActive ? activeTint : tint.opacity(hovering ? 1 : 0.78))
                .frame(width: diameter, height: diameter)
                .background {
                    Circle()
                        .fill(isActive ? activeTint.opacity(0.2) : (hovering ? Theme.controlHover : .clear))
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(help ?? "")
    }
}

/// Primary media / transport control.
struct TransportButton: View {
    let symbol: String
    var size: CGFloat = 18
    var diameter: CGFloat = 34
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .contentTransition(.symbolEffect(.replace.downUp))
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(hovering ? Theme.controlHover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.82))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// A capsule button with an optional icon.
struct PillButton: View {
    let title: String
    var symbol: String?
    var tint: Color = Theme.control
    var foreground: Color = .white
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                }
                Text(title).font(.notch(12, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(tint.opacity(hovering ? 1 : 0.85)))
            .brightness(hovering ? 0.06 : 0)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.92))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

// MARK: - Cards

struct CardBackground: ViewModifier {
    var padding: CGFloat = 12
    var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(hovering ? Theme.cardHover : Theme.card)
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                            .strokeBorder(Theme.cardStroke, lineWidth: 1)
                    }
            }
    }
}

extension View {
    func notchCard(padding: CGFloat = 12, hovering: Bool = false) -> some View {
        modifier(CardBackground(padding: padding, hovering: hovering))
    }
}

// MARK: - Shared namespace

private struct NotchNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Namespace for hero animations between the closed and open notch (album art).
    var notchNamespace: Namespace.ID? {
        get { self[NotchNamespaceKey.self] }
        set { self[NotchNamespaceKey.self] = newValue }
    }
}

extension View {
    @ViewBuilder
    func matchedInNotch(_ id: String, in namespace: Namespace.ID?, isSource: Bool = true) -> some View {
        if let namespace {
            matchedGeometryEffect(id: id, in: namespace, isSource: isSource)
        } else {
            self
        }
    }
}

// MARK: - Artwork

struct ArtworkView: View {
    let image: NSImage?
    var size: CGFloat
    var cornerRadius: CGFloat
    var glow: Color?
    var isPlaying = true

    var body: some View {
        ZStack {
            if let image {
                if let glow {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size, height: size)
                        .blur(radius: size * 0.22)
                        .opacity(isPlaying ? 0.6 : 0.25)
                        .scaleEffect(1.08)
                        .overlay(Rectangle().fill(glow).opacity(0.12).blendMode(.plusLighter))
                        .allowsHitTesting(false)
                }
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size, height: size)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.38, weight: .semibold))
                            .foregroundStyle(Theme.tertiary)
                    }
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(isPlaying ? 1 : 0.94)
    }
}

// MARK: - Marquee

/// Single-line text that scrolls when it doesn't fit, with soft faded edges.
struct MarqueeText: View {
    let text: String
    var font: Font
    var color: Color = .white
    var height: CGFloat
    var speed: Double = 28
    var gap: CGFloat = 36

    @State private var textWidth: CGFloat = 0
    @State private var scrolling = false

    var body: some View {
        GeometryReader { geometry in
            let overflows = textWidth > geometry.size.width + 1
            ZStack(alignment: .leading) {
                if overflows {
                    HStack(spacing: gap) {
                        label
                        label
                    }
                    .offset(x: scrolling ? -(textWidth + gap) : 0)
                    .animation(
                        scrolling
                            ? .linear(duration: Double(textWidth + gap) / speed).delay(1.6).repeatForever(autoreverses: false)
                            : .linear(duration: 0),
                        value: scrolling
                    )
                    .task(id: "\(text)|\(geometry.size.width)") {
                        scrolling = false
                        try? await Task.sleep(nanoseconds: 50_000_000)
                        scrolling = true
                    }
                } else {
                    label
                }
            }
            .frame(width: geometry.size.width, alignment: .leading)
            .mask {
                if overflows {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.92),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                } else {
                    Rectangle()
                }
            }
        }
        .frame(height: height)
        .background {
            label
                .fixedSize()
                .hidden()
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: TextWidthKey.self, value: proxy.size.width)
                })
        }
        .onPreferenceChange(TextWidthKey.self) { textWidth = $0 }
        .clipped()
    }

    private var label: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }
}

private struct TextWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Audio bars

/// The little equaliser beside the notch while music plays. Purely decorative (no audio
/// capture). The bars are Core Animation layers with repeating keyframe animations, so
/// they run in the window server's render loop and cost Brim's process nothing per frame.
struct AudioBars: NSViewRepresentable {
    var isPlaying: Bool
    var tint: Color
    var barCount = 4
    var maxHeight: CGFloat = 14

    static let barWidth: CGFloat = 3
    static let spacing: CGFloat = 2

    func makeNSView(context: Context) -> EqualizerView {
        EqualizerView(barCount: barCount, barWidth: Self.barWidth, spacing: Self.spacing, maxHeight: maxHeight)
    }

    func updateNSView(_ view: EqualizerView, context: Context) {
        view.update(isPlaying: isPlaying, color: NSColor(tint))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: EqualizerView, context: Context) -> CGSize? {
        CGSize(width: CGFloat(barCount) * Self.barWidth + CGFloat(barCount - 1) * Self.spacing, height: maxHeight)
    }
}

final class EqualizerView: NSView {
    private let barWidth: CGFloat
    private let spacing: CGFloat
    private let maxHeight: CGFloat
    private var bars: [CALayer] = []
    private var isPlaying = false
    private static let restingScale: CGFloat = 0.22

    init(barCount: Int, barWidth: CGFloat, spacing: CGFloat, maxHeight: CGFloat) {
        self.barWidth = barWidth
        self.spacing = spacing
        self.maxHeight = maxHeight
        super.init(frame: .zero)
        wantsLayer = true
        for _ in 0..<barCount {
            let bar = CALayer()
            bar.cornerRadius = barWidth / 2
            bar.backgroundColor = NSColor.white.cgColor
            bar.transform = CATransform3DMakeScale(1, Self.restingScale, 1)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(bars.count) * barWidth + CGFloat(bars.count - 1) * spacing, height: maxHeight)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let totalWidth = CGFloat(bars.count) * barWidth + CGFloat(bars.count - 1) * spacing
        let originX = (bounds.width - totalWidth) / 2
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: maxHeight)
            bar.position = CGPoint(x: originX + CGFloat(index) * (barWidth + spacing) + barWidth / 2, y: bounds.midY)
        }
        CATransaction.commit()
    }

    func update(isPlaying playing: Bool, color: NSColor) {
        for bar in bars {
            bar.backgroundColor = color.cgColor
        }
        guard playing != isPlaying || (playing && bars.first?.animation(forKey: "equalizer") == nil) else { return }
        isPlaying = playing
        playing ? startAnimating() : stopAnimating()
    }

    private func startAnimating() {
        for (index, bar) in bars.enumerated() {
            let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
            // A fixed, slightly irregular pattern per bar reads as music without randomness.
            let patterns: [[CGFloat]] = [
                [0.35, 0.9, 0.5, 1.0, 0.3, 0.75],
                [0.8, 0.4, 1.0, 0.55, 0.9, 0.3],
                [0.5, 1.0, 0.35, 0.7, 0.45, 0.95],
                [0.9, 0.3, 0.65, 0.4, 1.0, 0.55],
            ]
            let values = patterns[index % patterns.count]
            animation.values = (values + [values[0]]).map { NSNumber(value: Double($0)) }
            animation.duration = 1.1 + Double(index) * 0.17
            animation.calculationMode = .cubic
            animation.repeatCount = .infinity
            animation.beginTime = CACurrentMediaTime() - Double(index) * 0.23
            animation.isRemovedOnCompletion = false
            bar.add(animation, forKey: "equalizer")
        }
    }

    private func stopAnimating() {
        for bar in bars {
            let current = (bar.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat) ?? Self.restingScale
            bar.removeAnimation(forKey: "equalizer")
            let settle = CABasicAnimation(keyPath: "transform.scale.y")
            settle.fromValue = current
            settle.toValue = Self.restingScale
            settle.duration = 0.3
            settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.transform = CATransform3DMakeScale(1, Self.restingScale, 1)
            bar.add(settle, forKey: "settle")
        }
    }
}

// MARK: - Progress

struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat
    var tint: Color
    var track: Color = Theme.quaternary

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.0001, min(1, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// A slim, scrubbable progress bar that thickens on hover.
struct ScrubBar: View {
    var progress: Double
    var tint: Color = .white
    var onScrub: ((Double) -> Void)?

    @State private var hovering = false
    @State private var dragProgress: Double?

    var body: some View {
        GeometryReader { geometry in
            let value = dragProgress ?? progress
            let height: CGFloat = hovering || dragProgress != nil ? 7 : 4
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.quaternary)
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, geometry.size.width * CGFloat(min(1, max(0, value)))))
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard onScrub != nil else { return }
                        dragProgress = min(1, max(0, drag.location.x / max(1, geometry.size.width)))
                    }
                    .onEnded { _ in
                        if let dragProgress { onScrub?(dragProgress) }
                        dragProgress = nil
                    }
            )
        }
        .frame(height: 14)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hovering)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: dragProgress != nil)
    }
}

/// A plain horizontal level indicator.
struct LevelBar: View {
    var value: Double
    var tint: Color = .white
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.quaternary)
                Capsule().fill(tint).frame(width: max(height, geometry.size.width * CGFloat(min(1, max(0, value)))))
            }
        }
        .frame(height: height)
    }
}

/// A tiny filled line chart for system stats.
struct Sparkline: View {
    var values: [Double]
    var tint: Color
    var maxValue: Double? = nil

    var body: some View {
        GeometryReader { geometry in
            let peak = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: values.count > 1 ? geometry.size.width * CGFloat(index) / CGFloat(values.count - 1) : 0,
                    y: geometry.size.height * (1 - CGFloat(min(1, value / peak)))
                )
            }
            ZStack {
                if points.count > 1 {
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: geometry.size.height))
                        points.forEach { path.addLine(to: $0) }
                        path.addLine(to: CGPoint(x: points.last!.x, y: geometry.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    Path { path in
                        path.move(to: points[0])
                        points.dropFirst().forEach { path.addLine(to: $0) }
                    }
                    .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

// MARK: - Hover

/// Tracks hover with a short ease, for cards that light up under the pointer.
struct HoverState: ViewModifier {
    @Binding var isHovering: Bool

    func body(content: Content) -> some View {
        content.onHover { hovering in
            withAnimation(.easeOut(duration: 0.16)) { isHovering = hovering }
        }
    }
}

extension View {
    func trackingHover(_ binding: Binding<Bool>) -> some View {
        modifier(HoverState(isHovering: binding))
    }
}
