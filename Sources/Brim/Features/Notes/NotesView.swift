import BrimCore
import SwiftUI

/// Recent notes on the left; a scratch pad on the right that saves to Notes.
struct NotesView: View {
    @Environment(NotesService.self) private var notes
    @Environment(ActivityCenter.self) private var activities
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Recent Notes", systemImage: "note.text")
                        .font(.notch(12, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    IconButton(symbol: "arrow.up.forward.app", size: 10.5, diameter: 22, help: "Open Notes") { notes.openNotesApp() }
                }
                if notes.recents.isEmpty {
                    Text("Notes you save from Brim appear here.")
                        .font(.notch(11))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.top, 4)
                    Spacer()
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(notes.recents) { note in
                                RecentNoteRow(note: note)
                            }
                        }
                    }
                }
            }
            .frame(width: 250)

            NoteEditor()
        }
    }
}

private struct RecentNoteRow: View {
    let note: NotesService.Saved
    @Environment(NotesService.self) private var notes
    @State private var hovering = false

    var body: some View {
        Button { notes.open(note) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(note.title)
                    .font(.notch(12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(BrimFormat.age(of: note.date)).foregroundStyle(Theme.tertiary)
                    Text(note.preview.isEmpty ? "No additional text" : note.preview).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
                .font(.notch(10.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(PressableStyle(pressedScale: 0.97))
        .trackingHover($hovering)
        .contextMenu {
            Button("Open in Notes") { notes.open(note) }
            Button("Remove from List") { notes.forget(note) }
        }
    }
}

private struct NoteEditor: View {
    @Environment(NotesService.self) private var notes
    @Environment(ActivityCenter.self) private var activities
    @Environment(NotchModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var notes = notes
        let words = notes.draft.split { $0.isWhitespace || $0.isNewline }.count
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.notch(14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                if !notes.draft.isEmpty {
                    Text("\(words) word\(words == 1 ? "" : "s")")
                        .font(.notch(10))
                        .foregroundStyle(Theme.tertiary)
                    IconButton(symbol: "trash", size: 10.5, diameter: 22, help: "Discard draft") {
                        withAnimation(Motion.animation(.content, settings)) { notes.draft = "" }
                    }
                }
            }
            ZStack(alignment: .topLeading) {
                if notes.draft.isEmpty {
                    Text("Write a note, then save it to Notes. The first line is its title.")
                        .font(.notch(12.5))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.top, 1)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $notes.draft)
                    .font(.notch(12.5))
                    .foregroundStyle(.white)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .focused($focused)
            }
            HStack {
                if let error = notes.lastError {
                    Text(error).font(.notch(10)).foregroundStyle(Theme.orange).lineLimit(2)
                }
                Spacer()
                PillButton(
                    title: notes.isSaving ? "Saving…" : "Save to Notes",
                    symbol: "square.and.arrow.down",
                    tint: notes.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Theme.control : Theme.yellow,
                    foreground: notes.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Theme.tertiary : .black
                ) {
                    Task {
                        if await notes.save() {
                            activities.show(.status(symbol: "note.text.badge.plus", text: "Saved", tint: .yellow), duration: 1.8)
                            Haptics.tap(settings, .levelChange)
                        }
                    }
                }
                .disabled(notes.isSaving)
            }
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.card)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(focused ? Theme.yellow.opacity(0.55) : Theme.cardStroke))
        }
        .animation(.easeOut(duration: 0.15), value: focused)
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: model.focusRequest) { _, _ in
            focused = false
            DispatchQueue.main.async { focused = true }
        }
    }

    private var title: String {
        let first = notes.draft.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? "New Note" : first
    }
}
