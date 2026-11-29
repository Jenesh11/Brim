import BrimCore
import EventKit
import Observation
import SwiftUI

/// Today's remaining events for the Home tab. Read-only, and only after the user asks.
@MainActor
@Observable
final class CalendarService {
    struct Event: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let color: Color
        /// A Zoom, Meet, Teams or Webex link, for one-click Join.
        let joinURL: URL?
    }

    private(set) var status = EKEventStore.authorizationStatus(for: .event)
    private(set) var events: [Event] = []
    /// Events of the month shown in the Calendar tab, by start of day.
    private(set) var monthEvents: [Date: [Event]] = [:]
    private(set) var loadedMonth: Date?

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?

    var hasAccess: Bool { status == .fullAccess }
    var canRequest: Bool { status == .notDetermined }

    func start() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func requestAccess() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            status = EKEventStore.authorizationStatus(for: .event)
            refresh()
        }
    }

    private static let meetingHosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]

    private static func meetingLink(in event: EKEvent) -> URL? {
        if let url = event.url, isMeeting(url) { return url }
        let text = [event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        guard !text.isEmpty, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap(\.url).first(where: isMeeting)
    }

    private static func isMeeting(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return meetingHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    func refresh() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard hasAccess else {
            events = []
            monthEvents = [:]
            return
        }
        if let loadedMonth { loadMonth(containing: loadedMonth) }
        let now = Date()
        let calendar = Calendar.current
        let horizon = now.addingTimeInterval(36 * 3600)
        let predicate = store.predicateForEvents(withStart: calendar.startOfDay(for: now), end: horizon, calendars: nil)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return !lhs.isAllDay }
                return lhs.startDate < rhs.startDate
            }
            .prefix(4)
            .map(Self.event(from:))
    }

    private static func event(from event: EKEvent) -> Event {
        Event(
            id: (event.eventIdentifier ?? UUID().uuidString) + "\(event.startDate.timeIntervalSince1970)",
            title: event.title ?? "Untitled",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            color: Color(nsColor: event.calendar?.color ?? .systemBlue),
            joinURL: meetingLink(in: event)
        )
    }

    // MARK: Month

    /// Loads every event in the six-week grid around a month.
    func loadMonth(containing date: Date) {
        let calendar = Calendar.current
        guard let month = calendar.dateInterval(of: .month, for: date) else { return }
        loadedMonth = month.start
        guard hasAccess else { return }
        let start = calendar.date(byAdding: .day, value: -7, to: month.start) ?? month.start
        let end = calendar.date(byAdding: .day, value: 14, to: month.end) ?? month.end
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        var result: [Date: [Event]] = [:]
        for event in store.events(matching: predicate) {
            // Multi-day events appear on each day they cover.
            var day = calendar.startOfDay(for: event.startDate)
            let last = event.endDate.addingTimeInterval(-1)
            while day <= last, day < end {
                result[day, default: []].append(Self.event(from: event))
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        for key in result.keys {
            result[key]?.sort { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
                return lhs.start < rhs.start
            }
        }
        monthEvents = result
    }

    func events(on day: Date) -> [Event] {
        monthEvents[Calendar.current.startOfDay(for: day)] ?? []
    }

    /// Calendars events can be added to.
    var writableCalendars: [(id: String, title: String, color: Color)] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map { ($0.calendarIdentifier, $0.title, Color(nsColor: $0.color)) }
    }

    /// Adds an event from a line like "Lunch tomorrow 1pm @Work". Without a time it is
    /// all-day; without a date it goes on `day`. Returns the event's title and start.
    @discardableResult
    func addEvent(from text: String, on day: Date) throws -> (title: String, start: Date) {
        let (rest, tag) = NaturalDate.extractTag(text)
        let parsed = NaturalDate.parse(rest)
        let event = EKEvent(eventStore: store)
        event.title = parsed.title
        let calendar = Calendar.current
        if let date = parsed.date {
            event.startDate = date
            event.isAllDay = !parsed.hasTime
        } else {
            event.startDate = calendar.startOfDay(for: day)
            event.isAllDay = true
        }
        event.endDate = event.isAllDay
            ? calendar.date(byAdding: .day, value: 1, to: event.startDate)!
            : event.startDate.addingTimeInterval(3600)
        let calendars = store.calendars(for: .event).filter(\.allowsContentModifications)
        if let tag, let match = calendars.first(where: { $0.title.lowercased().hasPrefix(tag.lowercased()) }) {
            event.calendar = match
        } else {
            event.calendar = store.defaultCalendarForNewEvents ?? calendars.first
        }
        try store.save(event, span: .thisEvent)
        refresh()
        return (event.title, event.startDate)
    }
}
