import AppKit
import Observation
import SwiftUI

/// A login shell on a real pseudo-terminal, kept alive while Brim runs.
///
/// `/usr/bin/script` owns the PTY (so job control, Ctrl-C and `sudo` work); Brim talks
/// to it over pipes. The shell's line editor is turned off, so the terminal's own line
/// discipline handles echo and editing, and Brim renders the output with a small
/// VT100 subset: colours, carriage returns, backspace, erase-line and clear-screen.
/// Full-screen programs (vim, top) are better opened in Terminal, one click away.
@MainActor
@Observable
final class TerminalSession {
    struct Glyph: Equatable {
        var character: Character
        var style: UInt16
    }

    struct Style: Equatable, Hashable {
        var foreground: Int? // 0–15 ANSI, or 16–255 palette
        var bold = false
        var dim = false
        var underline = false
        var inverse = false
    }

    private(set) var lines: [[Glyph]] = [[]]
    private(set) var version = 0
    private(set) var isRunning = false
    private(set) var exitStatus: Int32?
    var input = ""

    @ObservationIgnored private(set) var styles: [Style] = [Style()]
    @ObservationIgnored private var styleIndex: [Style: UInt16] = [Style(): 0]
    @ObservationIgnored private var currentStyle = Style()
    @ObservationIgnored private var column = 0
    @ObservationIgnored private var escape: [Character]?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var inputPipe: Pipe?
    @ObservationIgnored private var pendingBytes = Data()
    @ObservationIgnored private var history: [String] = Prefs.value("terminalHistory", [String]())
    @ObservationIgnored private var historyCursor: Int?
    @ObservationIgnored private var shellPath = "/bin/zsh"

    private static let maxLines = 1200

    // MARK: Lifecycle

    func startIfNeeded(shell: String) {
        guard process == nil else { return }
        shellPath = FileManager.default.isExecutableFile(atPath: shell) ? shell : "/bin/zsh"
        let name = (shellPath as NSString).lastPathComponent
        var shellArguments = ["-i"]
        switch name {
        case "zsh": shellArguments = ["-i", "+Z"]
        case "bash": shellArguments = ["--noediting", "-i"]
        case "fish": shellArguments = ["-i"]
        default: break
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = ["-q", "/dev/null", shellPath] + shellArguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var environment = ProcessInfo.processInfo.environment
        environment["TERM"] = "xterm-256color"
        environment["COLUMNS"] = "120"
        environment["LINES"] = "40"
        environment["CLICOLOR"] = "1"
        environment["PROMPT_EOL_MARK"] = ""
        environment["TERM_PROGRAM"] = "Brim"
        environment.removeValue(forKey: "TERM_SESSION_ID")
        process.environment = environment

        let output = Pipe()
        let input = Pipe()
        process.standardOutput = output
        process.standardError = output
        process.standardInput = input

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.receive(data) }
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            DispatchQueue.main.async {
                guard let self else { return }
                output.fileHandleForReading.readabilityHandler = nil
                self.isRunning = false
                self.exitStatus = status
                self.process = nil
                self.inputPipe = nil
                self.feed("\r\n[Process exited — press Return to start a new shell]\r\n")
            }
        }
        do {
            try process.run()
            self.process = process
            inputPipe = input
            isRunning = true
            exitStatus = nil
        } catch {
            feed("Couldn't start \(shellPath): \(error.localizedDescription)\r\n")
        }
    }

    func terminate() {
        process?.terminate()
    }

    func restart(shell: String) {
        if let process {
            process.terminationHandler = nil
            process.terminate()
        }
        process = nil
        inputPipe = nil
        isRunning = false
        clear()
        startIfNeeded(shell: shell)
    }

    // MARK: Input

    /// Sends the typed line to the shell.
    func submit(shell: String) {
        let line = input
        input = ""
        historyCursor = nil
        guard isRunning else {
            restart(shell: shell)
            return
        }
        if !line.trimmingCharacters(in: .whitespaces).isEmpty, !isPasswordPrompt {
            history.removeAll { $0 == line }
            history.append(line)
            if history.count > 200 { history.removeFirst(history.count - 200) }
            Prefs.set(history, "terminalHistory")
        }
        if line.trimmingCharacters(in: .whitespaces) == "clear" {
            clear()
        }
        write(line + "\n")
    }

    func sendControl(_ character: Character) {
        guard let ascii = character.asciiValue else { return }
        write(String(UnicodeScalar(ascii & 0x1F)))
    }

    func write(_ text: String) {
        guard let handle = inputPipe?.fileHandleForWriting else { return }
        try? handle.write(contentsOf: Data(text.utf8))
    }

    func historyUp() {
        guard !history.isEmpty else { return }
        let next = max(0, (historyCursor ?? history.count) - 1)
        historyCursor = next
        input = history[next]
    }

    func historyDown() {
        guard let cursor = historyCursor else { return }
        if cursor + 1 < history.count {
            historyCursor = cursor + 1
            input = history[cursor + 1]
        } else {
            historyCursor = nil
            input = ""
        }
    }

    func clear() {
        lines = [[]]
        column = 0
        version += 1
    }

    /// Opens Terminal.app in the shell's current folder.
    func openInTerminal() {
        let folder = currentDirectory ?? FileManager.default.homeDirectoryForCurrentUser.path
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The shell's working directory, read from the process table.
    var currentDirectory: String? {
        guard let script = process?.processIdentifier else { return nil }
        // script → shell; find the shell child and ask lsof for its cwd.
        let pipe = Pipe()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "pid=$(pgrep -P \(script) | head -1); [ -n \"$pid\" ] && lsof -a -d cwd -p $pid -Fn | sed -n 's/^n//p'"]
        task.standardOutput = pipe
        try? task.run()
        task.waitUntilExit()
        let path = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    /// Whether the shell is asking for a password (input shouldn't be shown).
    var isPasswordPrompt: Bool {
        let tail = String((lines.last ?? []).suffix(60).map(\.character)).lowercased().trimmingCharacters(in: .whitespaces)
        return tail.contains("password") && tail.hasSuffix(":")
    }

    // MARK: Output

    private func receive(_ data: Data) {
        pendingBytes.append(data)
        // Hold back an incomplete UTF-8 sequence at the end of the chunk.
        var cut = pendingBytes.count
        var back = 0
        while back < 4, cut - back - 1 >= 0 {
            let byte = pendingBytes[pendingBytes.startIndex + cut - back - 1]
            if byte & 0b1100_0000 == 0b1000_0000 { back += 1; continue }
            let needed = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : byte >= 0xC0 ? 2 : 1
            if needed > back + 1 { cut = cut - back - 1 }
            break
        }
        let complete = pendingBytes.prefix(cut)
        pendingBytes = Data(pendingBytes.suffix(from: pendingBytes.startIndex + cut))
        feed(String(decoding: complete, as: UTF8.self))
    }

    private func feed(_ text: String) {
        for character in text {
            if var sequence = escape {
                sequence.append(character)
                if finishEscape(sequence) {
                    escape = nil
                } else {
                    escape = sequence
                }
                continue
            }
            switch character {
            case "\u{1B}":
                escape = []
            case "\r\n", "\n":
                newLine()
            case "\r":
                column = 0
            case "\u{08}":
                column = max(0, column - 1)
            case "\t":
                let spaces = 8 - column % 8
                for _ in 0..<spaces { put(" ") }
            case "\u{07}", "\u{00}":
                break
            default:
                if character.isASCII, let ascii = character.asciiValue, ascii < 0x20 { break }
                put(character)
            }
        }
        if lines.count > Self.maxLines {
            lines.removeFirst(lines.count - Self.maxLines)
        }
        version += 1
    }

    private func put(_ character: Character) {
        let style = index(of: currentStyle)
        var line = lines[lines.count - 1]
        if column < line.count {
            line[column] = Glyph(character: character, style: style)
        } else {
            while line.count < column { line.append(Glyph(character: " ", style: 0)) }
            line.append(Glyph(character: character, style: style))
        }
        lines[lines.count - 1] = line
        column += 1
    }

    private func newLine() {
        lines.append([])
        column = 0
    }

    private func index(of style: Style) -> UInt16 {
        if let existing = styleIndex[style] { return existing }
        let next = UInt16(styles.count)
        styles.append(style)
        styleIndex[style] = next
        return next
    }

    /// Consumes an escape sequence. Returns true once it is complete.
    private func finishEscape(_ sequence: [Character]) -> Bool {
        guard let first = sequence.first else { return false }
        switch first {
        case "[":
            guard sequence.count > 1, let last = sequence.last, let ascii = last.asciiValue, (0x40...0x7E).contains(ascii) else {
                return sequence.count > 64
            }
            let body = String(sequence.dropFirst().dropLast())
            let params = body.trimmingCharacters(in: CharacterSet(charactersIn: "?>")).split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
            handleCSI(last, params: params, isPrivate: body.hasPrefix("?"))
            return true
        case "]":
            // Operating-system command (window title); ends with BEL or ESC \.
            if sequence.last == "\u{07}" { return true }
            if sequence.count >= 2, sequence[sequence.count - 2] == "\u{1B}", sequence.last == "\\" { return true }
            return sequence.count > 512
        case "(", ")", "#":
            return sequence.count >= 2
        default:
            return true
        }
    }

    private func handleCSI(_ command: Character, params: [Int], isPrivate: Bool) {
        guard !isPrivate else { return }
        let n = max(1, params.first ?? 1)
        switch command {
        case "m": applySGR(params.isEmpty ? [0] : params)
        case "K":
            let mode = params.first ?? 0
            var line = lines[lines.count - 1]
            if mode == 0, column < line.count { line.removeSubrange(column...) }
            if mode == 2 { line.removeAll() }
            lines[lines.count - 1] = line
        case "J":
            if (params.first ?? 0) >= 2 { clear() }
        case "C": column += n
        case "D": column = max(0, column - n)
        case "G": column = max(0, n - 1)
        case "H", "f":
            if params.allSatisfy({ $0 <= 1 }) { column = 0 }
        default: break
        }
    }

    private func applySGR(_ params: [Int]) {
        var index = 0
        while index < params.count {
            let code = params[index]
            switch code {
            case 0: currentStyle = Style()
            case 1: currentStyle.bold = true
            case 2: currentStyle.dim = true
            case 4: currentStyle.underline = true
            case 7: currentStyle.inverse = true
            case 22: currentStyle.bold = false; currentStyle.dim = false
            case 24: currentStyle.underline = false
            case 27: currentStyle.inverse = false
            case 30...37: currentStyle.foreground = code - 30
            case 90...97: currentStyle.foreground = code - 90 + 8
            case 39: currentStyle.foreground = nil
            case 38:
                if index + 2 < params.count, params[index + 1] == 5 {
                    currentStyle.foreground = params[index + 2]
                    index += 2
                } else if index + 4 < params.count, params[index + 1] == 2 {
                    index += 4
                }
            case 48:
                if index + 1 < params.count { index += params[index + 1] == 5 ? 2 : 4 }
            default: break
            }
            index += 1
        }
    }

    // MARK: Rendering

    static let palette: [Color] = [
        Color(white: 0.35), Color(red: 1.0, green: 0.42, blue: 0.4), Color(red: 0.45, green: 0.86, blue: 0.5), Color(red: 0.98, green: 0.82, blue: 0.4),
        Color(red: 0.45, green: 0.65, blue: 1.0), Color(red: 0.85, green: 0.55, blue: 1.0), Color(red: 0.4, green: 0.85, blue: 0.9), Color(white: 0.85),
        Color(white: 0.5), Color(red: 1.0, green: 0.55, blue: 0.52), Color(red: 0.6, green: 0.95, blue: 0.62), Color(red: 1.0, green: 0.9, blue: 0.55),
        Color(red: 0.6, green: 0.75, blue: 1.0), Color(red: 0.92, green: 0.7, blue: 1.0), Color(red: 0.6, green: 0.95, blue: 1.0), .white,
    ]

    static func color(_ index: Int) -> Color {
        if index < 16 { return palette[index] }
        if index >= 232 {
            let level = Double(index - 232) / 23 * 0.85 + 0.1
            return Color(white: level)
        }
        let value = index - 16
        let r = Double(value / 36) / 5, g = Double((value / 6) % 6) / 5, b = Double(value % 6) / 5
        return Color(red: r, green: g, blue: b)
    }

    func attributed(_ line: [Glyph]) -> AttributedString {
        var result = AttributedString()
        var start = 0
        while start < line.count {
            let style = line[start].style
            var end = start
            while end < line.count, line[end].style == style { end += 1 }
            var run = AttributedString(String(line[start..<end].map(\.character)))
            let resolved = styles[Int(style)]
            var color = resolved.foreground.map(Self.color) ?? Color.white.opacity(0.9)
            if resolved.dim { color = color.opacity(0.6) }
            if resolved.inverse {
                run.backgroundColor = color
                run.foregroundColor = .black
            } else {
                run.foregroundColor = color
            }
            if resolved.bold { run.font = .system(size: 11.5, weight: .bold, design: .monospaced) }
            if resolved.underline { run.underlineStyle = .single }
            result += run
            start = end
        }
        return result
    }
}
