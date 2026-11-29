import AppKit
import SwiftUI

/// The shell, with the prompt and what you type on the last line like a real terminal.
/// ↑/↓ walk history, ⌃C interrupts, ⌃D sends end-of-file, ⌃L clears.
struct TerminalView: View {
    @Environment(TerminalSession.self) private var terminal
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var model
    @FocusState private var focused: Bool

    private let font = Font.system(size: 11.5, weight: .regular, design: .monospaced)

    var body: some View {
        VStack(spacing: 6) {
            toolbar
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        let lines = terminal.lines
                        ForEach(0..<max(0, lines.count - 1), id: \.self) { index in
                            Text(terminal.attributed(lines[index]))
                                .font(font)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        promptLine(lines.last ?? [])
                            .id("bottom")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .onChange(of: terminal.version) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(focused ? Color.white.opacity(0.16) : Theme.cardStroke))
            }
            .contentShape(Rectangle())
            .onTapGesture { focusPrompt() }
        }
        .onAppear {
            terminal.startIfNeeded(shell: settings.terminalShell)
            focusPrompt()
        }
        .onChange(of: model.focusRequest) { _, _ in focusPrompt() }
        .tabKeys(.terminal, handleKey)
    }

    /// Puts the cursor on the prompt. FocusState may already read true from before the
    /// panel took the keyboard, so drop it first or the field never becomes first responder.
    private func focusPrompt() {
        focused = false
        DispatchQueue.main.async { focused = true }
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(terminal.isRunning ? Theme.green : Theme.tertiary)
                .frame(width: 6, height: 6)
            Image(systemName: "terminal.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            Text((settings.terminalShell as NSString).lastPathComponent)
                .font(.notch(11.5, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            Spacer()
            IconButton(symbol: "stop.circle", size: 11, diameter: 24, help: "Interrupt (⌃C)") { terminal.sendControl("c") }
            IconButton(symbol: "eraser", size: 11, diameter: 24, help: "Clear (⌃L)") { terminal.clear() }
            IconButton(symbol: "arrow.clockwise", size: 11, diameter: 24, help: "New shell") { terminal.restart(shell: settings.terminalShell) }
            IconButton(symbol: "arrow.up.forward.app", size: 11, diameter: 24, help: "Open this folder in Terminal") {
                terminal.openInTerminal()
                model.close()
            }
        }
    }

    private func promptLine(_ line: [TerminalSession.Glyph]) -> some View {
        @Bindable var terminal = terminal
        return HStack(spacing: 0) {
            Text(terminal.attributed(line))
                .font(font)
                .lineLimit(1)
                .fixedSize()
            Group {
                if terminal.isPasswordPrompt {
                    SecureField("", text: $terminal.input)
                } else {
                    TextField("", text: $terminal.input)
                }
            }
            .textFieldStyle(.plain)
            .font(font)
            .foregroundStyle(.white)
            .focused($focused)
            .onSubmit { terminal.submit(shell: settings.terminalShell) }
            .padding(.leading, line.isEmpty || line.last?.character == " " ? 0 : 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 18)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.shortcutModifiers
        if modifiers == .control, let key = event.charactersIgnoringModifiers?.lowercased().first {
            switch key {
            case "c":
                terminal.input = ""
                terminal.sendControl("c")
                return true
            case "d":
                terminal.sendControl("d")
                return true
            case "l":
                terminal.clear()
                terminal.write("\n")
                return true
            case "z":
                terminal.sendControl("z")
                return true
            default:
                break
            }
        }
        if modifiers.isEmpty || modifiers == .shift {
            switch event.keyCode {
            case 126: terminal.historyUp(); return true
            case 125: terminal.historyDown(); return true
            case 48: terminal.input += "    "; return true
            default: break
            }
        }
        if modifiers == .command, event.charactersIgnoringModifiers == "k" {
            terminal.clear()
            return true
        }
        return false
    }
}
