import AppKit
import SwiftUI

/// Scripts and an editor; Start turns the notch into a teleprompter under the camera.
struct PrompterView: View {
    @Environment(PrompterStore.self) private var prompter

    var body: some View {
        ZStack {
            if prompter.isRunning {
                PrompterReader()
                    .transition(.notchContent)
            } else {
                PrompterEditor()
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: prompter.isRunning)
    }
}

private struct PrompterEditor: View {
    @Environment(PrompterStore.self) private var prompter
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Scripts", systemImage: "text.alignleft")
                        .font(.notch(12, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    IconButton(symbol: "plus", size: 11, diameter: 22, help: "New script") {
                        withAnimation(Motion.animation(.content, settings)) { prompter.newScript() }
                        focused = true
                    }
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        ForEach(prompter.scripts) { script in
                            ScriptRow(script: script, isSelected: prompter.selected?.id == script.id)
                        }
                    }
                }
            }
            .frame(width: 190)

            VStack(alignment: .leading, spacing: 7) {
                if settings.prompterHideFromSharing {
                    HStack(spacing: 7) {
                        Image(systemName: "eye.slash.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.orange)
                        Text("Hidden from screen sharing while you read")
                            .font(.notch(11.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button("Show in Sharing") { settings.prompterHideFromSharing = false }
                            .buttonStyle(PressableStyle(pressedScale: 0.94))
                            .font(.notch(10.5, weight: .bold))
                            .foregroundStyle(Theme.orange)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.orange.opacity(0.14)))
                } else {
                    HStack(spacing: 7) {
                        Image(systemName: "eye.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.yellow)
                        Text("Check your sharing preview — the prompter is visible to others")
                            .font(.notch(11.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button("Hide from Sharing") { settings.prompterHideFromSharing = true }
                            .buttonStyle(PressableStyle(pressedScale: 0.94))
                            .font(.notch(10.5, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(Capsule().fill(Theme.yellow))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.yellow.opacity(0.12)))
                }

                let words = prompter.selected?.wordCount ?? 0
                HStack {
                    Text("\(words) words · \(duration(words)) at \(settings.prompterWPM) wpm")
                        .font(.notch(10.5))
                        .foregroundStyle(Theme.tertiary)
                        .monospacedDigit()
                    Spacer()
                    Button { prompter.importFile() } label: {
                        Label("Import…", systemImage: "square.and.arrow.down").font(.notch(10.5, weight: .semibold))
                    }
                    .buttonStyle(PressableStyle(pressedScale: 0.94))
                    .foregroundStyle(Theme.secondary)
                }

                ZStack(alignment: .topLeading) {
                    if (prompter.selected?.text ?? "").isEmpty {
                        Text("Paste or type your script here, or import a PDF or document…")
                            .font(.notch(12.5))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: Binding(get: { prompter.selected?.text ?? "" }, set: { prompter.update($0) }))
                        .font(.notch(12.5))
                        .foregroundStyle(.white)
                        .scrollContentBackground(.hidden)
                        .focused($focused)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(focused ? Theme.accent.opacity(0.5) : Theme.cardStroke)))

                HStack(spacing: 8) {
                    NotchChips(
                        options: PrompterStore.Speed.allCases.map { ($0.rawValue, $0.title) },
                        selection: Binding(get: { nearestSpeed }, set: { settings.prompterWPM = $0 })
                    )
                    Spacer()
                    IconButton(symbol: prompter.voicePacing ? "mic.fill" : "mic.slash", size: 11.5, diameter: 26, isActive: prompter.voicePacing, activeTint: Theme.green, help: "Voice pacing — scroll only while you speak") {
                        prompter.setVoicePacing(!prompter.voicePacing)
                    }
                    PillButton(title: "Start", symbol: "play.fill", tint: words == 0 ? Theme.control : Color(red: 0.95, green: 0.45, blue: 0.75), foreground: words == 0 ? Theme.tertiary : .white) {
                        guard words > 0 else { return }
                        model.isPinned = true
                        prompter.start(wpm: settings.prompterWPM)
                        Haptics.tap(settings, .levelChange)
                    }
                    .disabled(words == 0)
                }
            }
        }
    }

    private var nearestSpeed: Int {
        PrompterStore.Speed.allCases.min { abs($0.rawValue - settings.prompterWPM) < abs($1.rawValue - settings.prompterWPM) }?.rawValue ?? 150
    }

    private func duration(_ words: Int) -> String {
        let seconds = Int(Double(words) / Double(max(60, settings.prompterWPM)) * 60)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct ScriptRow: View {
    let script: PrompterStore.Script
    let isSelected: Bool
    @Environment(PrompterStore.self) private var prompter
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        Button {
            prompter.selectedID = script.id
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : Theme.tertiary)
                Text(script.title)
                    .font(.notch(11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : Theme.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Color.white.opacity(0.14) : (hovering ? Theme.cardHover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.97))
        .trackingHover($hovering)
        .contextMenu {
            Button("Delete Script", role: .destructive) {
                withAnimation(Motion.animation(.content, settings)) { prompter.delete(script) }
            }
        }
    }
}

/// The script scrolling up under the camera, with a reading guide in the middle.
private struct PrompterReader: View {
    @Environment(PrompterStore.self) private var prompter
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var model
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geometry in
                let width = min(geometry.size.width, 660)
                Text(prompter.selected?.text ?? "")
                    .font(.system(size: settings.prompterFontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineSpacing(settings.prompterFontSize * 0.28)
                    .multilineTextAlignment(.center)
                    .frame(width: width)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(GeometryReader { text in
                        Color.clear.onAppear { prompter.contentHeight = text.size.height }
                            .onChange(of: text.size.height) { _, height in prompter.contentHeight = height }
                    })
                    // Start with the first line on the reading guide.
                    .offset(y: geometry.size.height * 0.32 - prompter.offset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .onAppear { prompter.viewportHeight = geometry.size.height }
            }
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.22),
                    .init(color: .black, location: 0.7),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .topLeading) {
                if prompter.voicePacing {
                    HStack(spacing: 4) {
                        Image(systemName: prompter.isSpeaking ? "waveform" : "mic.fill")
                            .symbolEffect(.variableColor.iterative, isActive: prompter.isSpeaking)
                        Text(prompter.isSpeaking ? "Following you" : "Waiting for you")
                    }
                    .font(.notch(10, weight: .semibold))
                    .foregroundStyle(prompter.isSpeaking ? Theme.green : Theme.tertiary)
                    .padding(6)
                }
            }
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                prompter.setPaused(inside)
            }
            .onScrollWheel { delta in prompter.nudge(by: -delta) }

            HStack(spacing: 8) {
                LevelBar(value: prompter.progress, tint: Color(red: 0.95, green: 0.45, blue: 0.75), height: 3)
                IconButton(symbol: "backward.end.fill", size: 10, diameter: 22, help: "Back to the start") { prompter.rewind() }
                IconButton(symbol: prompter.isPaused ? "play.fill" : "pause.fill", size: 10, diameter: 22, help: "Play or pause (Space)") { prompter.togglePause() }
                IconButton(symbol: "minus", size: 10, diameter: 22, help: "Slower (←)") { changeSpeed(-15) }
                Text("\(settings.prompterWPM) wpm")
                    .font(.notch(10.5, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .monospacedDigit()
                    .frame(width: 58)
                IconButton(symbol: "plus", size: 10, diameter: 22, help: "Faster (→)") { changeSpeed(15) }
                IconButton(symbol: "textformat.size", size: 10, diameter: 22, help: "Text size") {
                    settings.prompterFontSize = settings.prompterFontSize >= 30 ? 18 : settings.prompterFontSize + 4
                }
                PillButton(title: "Stop", symbol: "stop.fill", tint: Theme.red.opacity(0.8)) { stop() }
            }
        }
        .tabKeys(.prompter) { event in
            switch event.keyCode {
            case 49: prompter.togglePause(); return true
            case 53: stop(); return true
            case 123: changeSpeed(-15); return true
            case 124: changeSpeed(15); return true
            case 126: prompter.nudge(by: -30); return true
            case 125: prompter.nudge(by: 30); return true
            default: return false
            }
        }
    }

    private func changeSpeed(_ delta: Int) {
        settings.prompterWPM = min(320, max(80, settings.prompterWPM + delta))
        prompter.restartTimer(wpm: settings.prompterWPM)
    }

    private func stop() {
        prompter.stop()
        model.isPinned = false
    }
}

/// Reports trackpad and wheel scrolling over a view.
private struct ScrollWheelReader: NSViewRepresentable {
    let onScroll: (CGFloat) -> Void

    func makeNSView(context: Context) -> ScrollCatcher {
        let view = ScrollCatcher()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ view: ScrollCatcher, context: Context) {
        view.onScroll = onScroll
    }

    final class ScrollCatcher: NSView {
        var onScroll: ((CGFloat) -> Void)?
        override func scrollWheel(with event: NSEvent) {
            onScroll?(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 8))
        }
    }
}

private extension View {
    func onScrollWheel(_ action: @escaping (CGFloat) -> Void) -> some View {
        overlay(ScrollWheelReader(onScroll: action))
    }
}
