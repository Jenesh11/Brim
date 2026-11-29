import AppKit
import SwiftUI

/// Small caps label above a group of controls.
struct NotchSectionTitle: View {
    let text: String
    var trailing: String?

    init(_ text: String, trailing: String? = nil) {
        self.text = text
        self.trailing = trailing
    }

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.notch(10, weight: .bold))
                .foregroundStyle(Theme.tertiary)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.notch(10, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.horizontal, 2)
    }
}

/// A rounded text field in the notch's style, with a leading icon and optional
/// trailing accessory. Focuses itself whenever the notch asks a tab to take the keyboard.
struct NotchField<Trailing: View>: View {
    var symbol: String?
    var symbolTint: Color = Theme.tertiary
    var placeholder: String
    @Binding var text: String
    var font: Font = .notch(13)
    var height: CGFloat = 32
    var autofocus = true
    var onSubmit: () -> Void = {}
    @ViewBuilder var trailing: Trailing

    @Environment(NotchModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 7) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(symbolTint)
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(font)
                .foregroundStyle(.white)
                .focused($focused)
                .onSubmit(onSubmit)
            trailing
        }
        .padding(.horizontal, 11)
        .frame(height: height)
        .background {
            RoundedRectangle(cornerRadius: height / 2.6, style: .continuous)
                .fill(Theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: height / 2.6, style: .continuous)
                        .strokeBorder(focused ? Theme.accent.opacity(0.75) : Theme.cardStroke, lineWidth: focused ? 1.2 : 1)
                )
        }
        .animation(.easeOut(duration: 0.15), value: focused)
        .onAppear { if autofocus { focusSoon() } }
        .onChange(of: model.focusRequest) { _, _ in if autofocus { focusSoon() } }
    }

    private func focusSoon() {
        // FocusState can say "focused" while the panel wasn't key yet, and setting it to
        // true again would then do nothing. Drop and retake it so the field really focuses.
        focused = false
        DispatchQueue.main.async { focused = true }
    }
}

extension NotchField where Trailing == EmptyView {
    init(symbol: String? = nil, symbolTint: Color = Theme.tertiary, placeholder: String, text: Binding<String>, font: Font = .notch(13), height: CGFloat = 32, autofocus: Bool = true, onSubmit: @escaping () -> Void = {}) {
        self.init(symbol: symbol, symbolTint: symbolTint, placeholder: placeholder, text: text, font: font, height: height, autofocus: autofocus, onSubmit: onSubmit) { EmptyView() }
    }
}

/// A centred icon, title and hint for empty lists and missing permissions.
struct NotchEmptyState<Action: View>: View {
    let symbol: String
    let title: String
    var message: String?
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
                .symbolRenderingMode(.hierarchical)
            Text(title)
                .font(.notch(13, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            if let message {
                Text(message)
                    .font(.notch(11))
                    .foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            action.padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension NotchEmptyState where Action == EmptyView {
    init(symbol: String, title: String, message: String? = nil) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}

/// A row of capsule choices with a sliding highlight.
struct NotchChips<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var font: Font = .notch(11, weight: .semibold)
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = value }
                } label: {
                    Text(title)
                        .font(font)
                        .foregroundStyle(selection == value ? .white : Theme.tertiary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background {
                            if selection == value {
                                Capsule().fill(Color.white.opacity(0.15)).matchedGeometryEffect(id: "chip", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle(pressedScale: 0.92))
            }
        }
        .padding(2)
        .background(Capsule().fill(Theme.card))
    }
}

/// A keyboard hint like "⌘ ↩ Download".
struct KeyHint: View {
    let keys: [String]
    let label: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 16, minHeight: 16)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.1)))
            }
            Text(label)
                .font(.notch(10, weight: .medium))
                .foregroundStyle(Theme.tertiary)
        }
    }
}

/// A checkbox circle that fills in with a spring when ticked.
struct CheckCircle: View {
    let isOn: Bool
    var tint: Color = Theme.accent
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            Circle().strokeBorder(isOn ? tint : Color.white.opacity(0.35), lineWidth: 1.5)
            if isOn {
                Circle().fill(tint)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.55, weight: .heavy))
                    .foregroundStyle(.black.opacity(0.75))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        // The whole circle and a little around it is clickable, not just the outline.
        .padding(5)
        .contentShape(Circle())
        .animation(.spring(response: 0.28, dampingFraction: 0.6), value: isOn)
    }
}

/// Types text into whatever text field is focused in the app you're using, the way a
/// keyboard would. Needs Accessibility permission; without it the text is copied instead.
@MainActor
enum TextInserter {
    enum Outcome { case typed, copied }

    static var canType: Bool { AXIsProcessTrusted() }

    static func askForPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    static func insert(_ text: String) -> Outcome {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        guard canType else { return .copied }
        // Hand the keyboard back to the app underneath the notch, then type into it.
        NSApp.keyWindow?.resignKey()
        NSWorkspace.shared.frontmostApplication?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            let source = CGEventSource(stateID: .combinedSessionState)
            var units = Array(text.utf16)
            for keyDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: keyDown) else { continue }
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
                event.post(tap: .cghidEventTap)
            }
        }
        return .typed
    }
}

/// Registers a keyboard handler for a tab while its view is on screen.
struct TabKeyHandler: ViewModifier {
    let tab: NotchTab
    let handler: (NSEvent) -> Bool
    @Environment(NotchModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onAppear { model.keyHandlers[tab] = handler }
            .onDisappear { model.keyHandlers[tab] = nil }
    }
}

extension View {
    func tabKeys(_ tab: NotchTab, _ handler: @escaping (NSEvent) -> Bool) -> some View {
        modifier(TabKeyHandler(tab: tab, handler: handler))
    }
}

extension NSEvent {
    /// Modifier keys that matter for shortcuts.
    var shortcutModifiers: NSEvent.ModifierFlags {
        modifierFlags.intersection([.command, .option, .control, .shift])
    }
}

/// Runs a command-line tool off the main thread and returns its output.
enum Shell {
    @discardableResult
    static func run(_ launchPath: String, _ arguments: [String], input: String? = nil, timeout: TimeInterval = 20) async -> (status: Int32, output: String) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: launchPath)
                process.arguments = arguments
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                let inputPipe = Pipe()
                if input != nil { process.standardInput = inputPipe }
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: (-1, error.localizedDescription))
                    return
                }
                if let input {
                    inputPipe.fileHandleForWriting.write(Data(input.utf8))
                    try? inputPipe.fileHandleForWriting.close()
                }
                let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                killer.cancel()
                continuation.resume(returning: (process.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }

    /// Runs AppleScript through osascript, so Brim never blocks on the target app.
    static func appleScript(_ source: String, timeout: TimeInterval = 15) async -> (ok: Bool, output: String) {
        let result = await run("/usr/bin/osascript", ["-"], input: source, timeout: timeout)
        return (result.status == 0, result.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Quotes a string for an AppleScript literal.
    static func appleScriptString(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

/// A small JSON file in Application Support, for stores that persist a list.
enum JSONStore {
    static func load<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        let url = AppInfo.supportDirectory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        let url = AppInfo.supportDirectory.appendingPathComponent(name)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
