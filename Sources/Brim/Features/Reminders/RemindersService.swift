import BrimCore
import EventKit
import Observation
import SwiftUI

/// Incomplete reminders from the Reminders app, with add, complete and delete.
@MainActor
@Observable
final class RemindersService {
    struct Item: Identifiable, Equatable {
        let id: String
        var title: String
        var due: Date?
        var hasTime: Bool
        var color: Color
        var listName: String
        var isCompleted: Bool
        var isFlaggedHigh: Bool

        var isOverdue: Bool {
            guard let due, !isCompleted else { return false }
            if hasTime { return due < Date() }
            return due < Calendar.current.startOfDay(for: Date())
        }
    }

    private(set) var status = EKEventStore.authorizationStatus(for: .reminder)
    private(set) var items: [Item] = []
    private(set) var isLoading = false

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var started = false

    var hasAccess: Bool { status == .fullAccess }
    var canRequest: Bool { status == .notDetermined }

    /// Starts listening for changes. Called the first time the tab appears.
    func start() {
        guard !started else { refresh(); return }
        started = true
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func requestAccess() {
        Task {
            _ = try? await store.requestFullAccessToReminders()
            status = EKEventStore.authorizationStatus(for: .reminder)
            refresh()
        }
    }

    func refresh() {
        status = EKEventStore.authorizationStatus(for: .reminder)
        guard hasAccess else {
            items = []
            return
        }
        isLoading = items.isEmpty
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let mapped = (reminders ?? []).map(Self.item(from:))
            DispatchQueue.main.async {
                guard let self else { return }
                // Keep just-completed items briefly so their tick can animate.
                let completing = self.items.filter(\.isCompleted)
                self.items = Self.sorted(mapped + completing.filter { done in !mapped.contains { $0.id == done.id } })
                self.isLoading = false
            }
        }
    }

    private static func item(from reminder: EKReminder) -> Item {
        let components = reminder.dueDateComponents
        let hasTime = components?.hour != nil
        let due = components.flatMap { Calendar.current.date(from: $0) }
        return Item(
            id: reminder.calendarItemIdentifier,
            title: reminder.title ?? "Untitled",
            due: due,
            hasTime: hasTime,
            color: Color(nsColor: reminder.calendar?.color ?? .systemOrange),
            listName: reminder.calendar?.title ?? "",
            isCompleted: reminder.isCompleted,
            isFlaggedHigh: reminder.priority == 1
        )
    }

    private static func sorted(_ items: [Item]) -> [Item] {
        items.sorted { lhs, rhs in
            switch (lhs.due, rhs.due) {
            case let (l?, r?): return l < r
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    var lists: [(id: String, title: String, color: Color)] {
        guard hasAccess else { return [] }
        return store.calendars(for: .reminder)
            .filter(\.allowsContentModifications)
            .map { ($0.calendarIdentifier, $0.title, Color(nsColor: $0.color)) }
    }

    /// Adds a reminder. Dates typed in the title ("call mum tomorrow 6pm") are used
    /// when `due` isn't given; "@List" chooses a list.
    func add(_ text: String, due explicitDue: Date? = nil, explicitHasTime: Bool = false) throws {
        let (rest, tag) = NaturalDate.extractTag(text)
        let parsed = NaturalDate.parse(rest)
        let reminder = EKReminder(eventStore: store)
        reminder.title = parsed.title
        let due = explicitDue ?? parsed.date
        let hasTime = explicitDue != nil ? explicitHasTime : parsed.hasTime
        if let due {
            let units: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            reminder.dueDateComponents = Calendar.current.dateComponents(units, from: due)
            if hasTime { reminder.addAlarm(EKAlarm(absoluteDate: due)) }
        }
        let lists = store.calendars(for: .reminder).filter(\.allowsContentModifications)
        if let tag, let match = lists.first(where: { $0.title.lowercased().hasPrefix(tag.lowercased()) }) {
            reminder.calendar = match
        } else {
            reminder.calendar = store.defaultCalendarForNewReminders() ?? lists.first
        }
        try store.save(reminder, commit: true)
        refresh()
    }

    /// Ticks a reminder off (or back on). The row lingers for a moment so the tick shows.
    func toggle(_ item: Item) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted.toggle()
        try? store.save(reminder, commit: true)
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].isCompleted = reminder.isCompleted
        }
        if reminder.isCompleted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                guard let self else { return }
                if let index = self.items.firstIndex(where: { $0.id == item.id }), self.items[index].isCompleted {
                    self.items.remove(at: index)
                }
            }
        }
    }

    func delete(_ item: Item) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        try? store.remove(reminder, commit: true)
        items.removeAll { $0.id == item.id }
    }
}
