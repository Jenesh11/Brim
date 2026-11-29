import AppKit
import BrimCore
import SwiftUI

/// A month on the left with dots under busy days; the chosen day's agenda and a
/// natural-language quick add on the right.
struct CalendarTabView: View {
    @Environment(CalendarService.self) private var calendar
    @Environment(ActivityCenter.self) private var activities
    @Environment(AppSettings.self) private var settings

    @State private var month = Calendar.current.startOfDay(for: Date())
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var draft = ""
    @State private var monthDirection: CGFloat = 1

    var body: some View {
        if calendar.hasAccess {
            HStack(alignment: .top, spacing: 16) {
                MonthGrid(month: month, selected: $selected, direction: monthDirection) { delta in
                    shiftMonth(by: delta)
                }
                .frame(width: 272)

                Rectangle().fill(Color.white.opacity(0.07)).frame(width: 1)

                DayAgenda(day: selected, draft: $draft, onAdd: addEvent)
            }
            .onAppear { calendar.loadMonth(containing: month) }
        } else {
            NotchEmptyState(
                symbol: "calendar.badge.exclamationmark",
                title: "See your calendar here",
                message: "Brim reads your events to show the month and today's agenda, and adds events you type."
            ) {
                PillButton(title: calendar.canRequest ? "Allow Calendar Access" : "Open Privacy Settings", symbol: "calendar", tint: Theme.accent) {
                    if calendar.canRequest {
                        calendar.requestAccess()
                    } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }

    private func shiftMonth(by delta: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: delta, to: month) else { return }
        monthDirection = CGFloat(delta)
        withAnimation(Motion.animation(.content, settings)) { month = next }
        calendar.loadMonth(containing: next)
        Haptics.tap(settings)
    }

    private func addEvent() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        do {
            let added = try calendar.addEvent(from: text, on: selected)
            let day = Calendar.current.startOfDay(for: added.start)
            withAnimation(Motion.animation(.content, settings)) {
                draft = ""
                selected = day
                if !Calendar.current.isDate(day, equalTo: month, toGranularity: .month) { month = day }
            }
            calendar.loadMonth(containing: day)
            activities.show(.status(symbol: "calendar.badge.plus", text: "Added", tint: .green), duration: 1.8)
        } catch {
            activities.show(.status(symbol: "exclamationmark.triangle.fill", text: "Can't add", tint: .orange), duration: 2.2)
        }
    }
}

// MARK: - Month

private struct MonthGrid: View {
    let month: Date
    @Binding var selected: Date
    let direction: CGFloat
    let shift: (Int) -> Void

    @Environment(CalendarService.self) private var calendarService
    @Environment(AppSettings.self) private var settings

    private var cal: Calendar { Calendar.current }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.notch(13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Spacer()
                if !cal.isDate(month, equalTo: Date(), toGranularity: .month) || !cal.isDateInToday(selected) {
                    Button("Today") {
                        let today = cal.startOfDay(for: Date())
                        let delta = cal.dateComponents([.month], from: cal.dateInterval(of: .month, for: month)!.start, to: cal.dateInterval(of: .month, for: today)!.start).month ?? 0
                        if delta != 0 { shift(delta) }
                        withAnimation(Motion.animation(.micro, settings)) { selected = today }
                    }
                    .buttonStyle(PressableStyle(pressedScale: 0.92))
                    .font(.notch(10.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .transition(.opacity)
                }
                IconButton(symbol: "chevron.left", size: 10, diameter: 22) { shift(-1) }
                IconButton(symbol: "chevron.right", size: 10, diameter: 22) { shift(1) }
            }
            HStack(spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.notch(9.5, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 2)
            ZStack {
                grid
                    .id(month)
                    .transition(.tabSlide(direction: direction))
            }
            .clipped()
        }
    }

    private var grid: some View {
        let days = gridDays
        return VStack(spacing: 2) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let day = days[row * 7 + column]
                        DayCell(
                            day: day,
                            inMonth: cal.isDate(day, equalTo: month, toGranularity: .month),
                            isToday: cal.isDateInToday(day),
                            isSelected: cal.isDate(day, inSameDayAs: selected),
                            dots: Array(calendarService.events(on: day).prefix(3).map(\.color))
                        ) {
                            withAnimation(Motion.animation(.micro, settings)) { selected = day }
                            Haptics.tap(settings)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private var weekdaySymbols: [String] {
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var gridDays: [Date] {
        let start = cal.dateInterval(of: .month, for: month)?.start ?? month
        let weekday = cal.component(.weekday, from: start)
        let offset = (weekday - cal.firstWeekday + 7) % 7
        let first = cal.date(byAdding: .day, value: -offset, to: start) ?? start
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: first) }
    }
}

private struct DayCell: View {
    let day: Date
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let dots: [Color]
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.notch(11.5, weight: isToday || isSelected ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(foreground)
                    .frame(width: 24, height: 22)
                    .background {
                        if isToday {
                            Circle().fill(Theme.accent)
                        } else if isSelected {
                            Circle().fill(Color.white.opacity(0.18))
                        } else if hovering {
                            Circle().fill(Color.white.opacity(0.08))
                        }
                    }
                HStack(spacing: 2) {
                    ForEach(Array(dots.enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 3.5, height: 3.5)
                    }
                }
                .frame(height: 3.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(pressedScale: 0.85))
        .onHover { hovering = $0 }
    }

    private var foreground: Color {
        if isToday { return .white }
        if !inMonth { return Theme.quaternary }
        return isSelected ? .white : .white.opacity(0.82)
    }
}

// MARK: - Agenda

private struct DayAgenda: View {
    let day: Date
    @Binding var draft: String
    let onAdd: () -> Void

    @Environment(CalendarService.self) private var calendar
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let events = calendar.events(on: day)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.notch(16, weight: .bold))
                    .foregroundStyle(.white)
                Text(day.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.notch(11, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
                Text("W\(Calendar.current.component(.weekOfYear, from: day))")
                    .font(.notch(10, weight: .bold))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.horizontal, 5)
                    .background(Capsule().fill(Theme.card))
                Spacer()
                IconButton(symbol: "arrow.up.forward.app", size: 11, diameter: 24, help: "Open Calendar") {
                    openCalendarApp()
                }
            }
            NotchField(symbol: "plus.circle.fill", symbolTint: Theme.accent, placeholder: "Add event, e.g. Lunch tomorrow 1pm @Work", text: $draft, font: .notch(12), height: 30, autofocus: false, onSubmit: onAdd) {
                if !draft.isEmpty {
                    Button("Add", action: onAdd)
                        .buttonStyle(PressableStyle(pressedScale: 0.92))
                        .font(.notch(11, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            if events.isEmpty {
                NotchEmptyState(symbol: "calendar.badge.checkmark", title: "Nothing scheduled", message: Calendar.current.isDateInToday(day) ? "Nothing left today." : nil)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(events) { event in
                            AgendaRow(event: event)
                                .transition(.opacity.combined(with: .move(edge: .trailing)))
                        }
                    }
                    .padding(.bottom, 2)
                }
                .animation(Motion.animation(.content, settings), value: events.map(\.id))
            }
        }
    }

    private var title: String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInTomorrow(day) { return "Tomorrow" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide))
    }

    private func openCalendarApp() {
        let interval = day.timeIntervalSinceReferenceDate
        if let url = URL(string: "ical://?date=\(interval)") ?? URL(string: "ical://") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct AgendaRow: View {
    let event: CalendarService.Event
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        let now = Date()
        let isNow = !event.isAllDay && event.start <= now && event.end > now
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 3.5, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.notch(12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(timeText)
                    .font(.notch(10.5))
                    .foregroundStyle(isNow ? event.color : Theme.tertiary)
            }
            Spacer(minLength: 6)
            if let url = event.joinURL, !event.isAllDay, event.end > now {
                PillButton(title: "Join", symbol: "video.fill", tint: Theme.green, foreground: .black) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isNow ? event.color.opacity(0.14) : (hovering ? Theme.cardHover : Theme.card)))
        .trackingHover($hovering)
    }

    private var timeText: String {
        if event.isAllDay { return "All day" }
        let start = settings.timeFormat.string(from: event.start)
        let end = settings.timeFormat.string(from: event.end)
        return "\(start) – \(end)"
    }
}
