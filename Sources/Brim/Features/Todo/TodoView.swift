import SwiftUI

/// A quick to-do list: type and press Return, tick things off, star what matters.
struct TodoView: View {
    @Environment(TodoStore.self) private var todo
    @Environment(AppSettings.self) private var settings
    @State private var draft = ""
    @State private var showDone = true

    var body: some View {
        VStack(spacing: 8) {
            NotchField(symbol: "plus.circle.fill", symbolTint: Theme.green, placeholder: "Add a task", text: $draft, font: .notch(12.5), height: 32, onSubmit: add) {
                Button("Add", action: add)
                    .buttonStyle(PressableStyle(pressedScale: 0.92))
                    .font(.notch(11, weight: .bold))
                    .foregroundStyle(draft.isEmpty ? Theme.tertiary : Theme.green)
                    .disabled(draft.isEmpty)
            }
            if todo.items.isEmpty {
                NotchEmptyState(symbol: "checkmark.circle", title: "Nothing to do", message: "Add a task above. Paste a list to add several at once.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(todo.open) { item in
                            TodoRow(item: item)
                                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                        }
                        if !todo.done.isEmpty {
                            HStack {
                                Button {
                                    withAnimation(Motion.animation(.content, settings)) { showDone.toggle() }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .rotationEffect(.degrees(showDone ? 90 : 0))
                                        Text("\(todo.done.count) completed")
                                            .font(.notch(10.5, weight: .bold))
                                    }
                                    .foregroundStyle(Theme.tertiary)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PressableStyle(pressedScale: 0.95))
                                Spacer()
                                Button("Clear") {
                                    withAnimation(Motion.animation(.content, settings)) { todo.clearDone() }
                                }
                                .buttonStyle(PressableStyle(pressedScale: 0.92))
                                .font(.notch(10.5, weight: .bold))
                                .foregroundStyle(Theme.tertiary)
                            }
                            .padding(.horizontal, 4)
                            .padding(.top, 4)
                            if showDone {
                                ForEach(todo.done) { item in
                                    TodoRow(item: item)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                        }
                    }
                    .padding(.bottom, 2)
                    .animation(Motion.animation(.content, settings), value: todo.items)
                }
            }
        }
    }

    private func add() {
        guard !draft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        withAnimation(Motion.animation(.content, settings)) {
            todo.add(draft)
            draft = ""
        }
        Haptics.tap(settings)
    }
}

private struct TodoRow: View {
    let item: TodoStore.Item
    @Environment(TodoStore.self) private var todo
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false
    @State private var editing = false
    @State private var text = ""

    var body: some View {
        HStack(spacing: 9) {
            Button {
                withAnimation(Motion.animation(.content, settings)) { todo.toggle(item) }
                Haptics.tap(settings, .levelChange)
            } label: {
                CheckCircle(isOn: item.isDone, tint: Theme.green, size: 17)
            }
            .buttonStyle(PressableStyle(pressedScale: 0.8))

            if editing {
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.notch(12.5))
                    .foregroundStyle(.white)
                    .onSubmit { commit() }
                    .onExitCommand { editing = false }
            } else {
                Text(item.title)
                    .font(.notch(12.5, weight: .medium))
                    .foregroundStyle(item.isDone ? Theme.tertiary : .white)
                    .strikethrough(item.isDone, color: Theme.tertiary)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        text = item.title
                        editing = true
                    }
            }
            Spacer(minLength: 4)
            if hovering || item.isStarred {
                Button { withAnimation(Motion.animation(.content, settings)) { todo.toggleStar(item) } } label: {
                    Image(systemName: item.isStarred ? "star.fill" : "star")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(item.isStarred ? Theme.yellow : Theme.tertiary)
                }
                .buttonStyle(PressableStyle())
                .help(item.isStarred ? "Unstar" : "Star — keeps it at the top")
            }
            if hovering {
                Button { withAnimation(Motion.animation(.content, settings)) { todo.delete(item) } } label: {
                    Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(PressableStyle())
                .help("Delete")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card.opacity(item.isDone ? 0.5 : 1)))
        .trackingHover($hovering)
        .help("Double-click to rename")
    }

    private func commit() {
        todo.rename(item, to: text)
        editing = false
    }
}
