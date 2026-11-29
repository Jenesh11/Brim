import AppKit
import Observation

/// A draft that survives closing the notch, saved to Apple Notes on request, plus the
/// notes saved from Brim so they're one click away.
@MainActor
@Observable
final class NotesService {
    struct Saved: Identifiable, Codable, Equatable {
        var id: String
        var title: String
        var preview: String
        var date: Date
    }

    var draft: String = Prefs.value("notesDraft", "") {
        didSet { Prefs.set(draft, "notesDraft") }
    }
    private(set) var recents: [Saved] = JSONStore.load("notes-recent.json", as: [Saved].self) ?? []
    private(set) var isSaving = false
    private(set) var lastError: String?

    /// Saves the draft as a new note in the Notes app. The first line becomes its title.
    func save() async -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSaving else { return false }
        isSaving = true
        lastError = nil
        defer { isSaving = false }

        var lines = text.components(separatedBy: .newlines)
        let title = lines.removeFirst().trimmingCharacters(in: .whitespaces)
        let body = lines.map { "<div>\(Self.html($0).isEmpty ? "<br>" : Self.html($0))</div>" }.joined()
        let html = "<div><h1>\(Self.html(title))</h1></div>" + body
        let script = """
        tell application "Notes"
            set theNote to make new note with properties {body:\(Shell.appleScriptString(html))}
            return id of theNote
        end tell
        """
        let result = await Shell.appleScript(script)
        guard result.ok, !result.output.isEmpty else {
            lastError = result.output.contains("-1743") ? "Allow Brim to control Notes in System Settings › Privacy & Security › Automation." : "Couldn't save to Notes."
            return false
        }
        let preview = lines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        recents.insert(Saved(id: result.output, title: title, preview: preview, date: Date()), at: 0)
        recents = Array(recents.prefix(20))
        JSONStore.save(recents, "notes-recent.json")
        draft = ""
        return true
    }

    func open(_ note: Saved) {
        Task {
            let script = """
            tell application "Notes"
                show note id \(Shell.appleScriptString(note.id))
                activate
            end tell
            """
            let result = await Shell.appleScript(script)
            if !result.ok {
                // The note was deleted in Notes; drop it from the list.
                forget(note)
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Notes.app"))
            }
        }
    }

    func forget(_ note: Saved) {
        recents.removeAll { $0.id == note.id }
        JSONStore.save(recents, "notes-recent.json")
    }

    func openNotesApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Notes.app"))
    }

    private static func html(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
