import Foundation
import Observation

/// A private to-do list stored in Application Support.
@MainActor
@Observable
final class TodoStore {
    struct Item: Identifiable, Codable, Equatable {
        var id = UUID()
        var title: String
        var isDone = false
        var isStarred = false
        var created = Date()
        var completed: Date?
    }

    private(set) var items: [Item] = JSONStore.load("todo.json", as: [Item].self) ?? []

    var open: [Item] {
        items.filter { !$0.isDone }.sorted { lhs, rhs in
            if lhs.isStarred != rhs.isStarred { return lhs.isStarred }
            return lhs.created > rhs.created
        }
    }

    var done: [Item] {
        items.filter(\.isDone).sorted { ($0.completed ?? .distantPast) > ($1.completed ?? .distantPast) }
    }

    func add(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Several lines pasted at once become several tasks.
        for line in trimmed.split(whereSeparator: \.isNewline) {
            let text = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^[-*•]\s*"#, with: "", options: .regularExpression)
            if !text.isEmpty { items.append(Item(title: text)) }
        }
        save()
    }

    func toggle(_ item: Item) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isDone.toggle()
        items[index].completed = items[index].isDone ? Date() : nil
        save()
    }

    func toggleStar(_ item: Item) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isStarred.toggle()
        save()
    }

    func rename(_ item: Item, to title: String) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { items.remove(at: index) } else { items[index].title = trimmed }
        save()
    }

    func delete(_ item: Item) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clearDone() {
        items.removeAll(where: \.isDone)
        save()
    }

    @ObservationIgnored private var savedItems: [Item]?

    /// Demo mode: shows these tasks without touching the saved list.
    func beginDemo(_ titles: [String]) {
        savedItems = items
        items = titles.map { Item(title: $0) }
    }

    func endDemo() {
        guard let savedItems else { return }
        items = savedItems
        self.savedItems = nil
    }

    private func save() {
        guard savedItems == nil else { return }
        JSONStore.save(items, "todo.json")
    }
}
