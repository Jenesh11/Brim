import AppKit
import SwiftUI

/// Reminders, with a quick-add field that understands "tomorrow 5pm" and "@List".
struct RemindersView: View {
    @Environment(RemindersService.self) private var reminders
    @Environment(ActivityCenter.self) private var activities
    @Environment(AppSettings.self) private var settings
    @Environment(NotchModel.self) private var model

    @State private var draft = ""
    @State private var pickedDate: Date?
    @State private var pickedHasTime = false
    @State private var showingPicker = false

    var body: some View {
        Group {
            if reminders.hasAccess {
                VStack(spacing: 10) {
                    addBar
                    content
                }
            } else {
                NotchEmptyState(
                    symbol: "checklist",
                    title: "Your reminders, right here",
                    message: "Brim shows what's due and adds reminders you type — \"call mum tomorrow 6pm\"."
                ) {
                    PillButton(title: reminders.canRequest ? "Allow Reminders Access" : "Open Privacy Settings", symbol: "checklist", tint: Theme.orange, foreground: .black) {
                        if reminders.canRequest {
                            reminders.requestAccess()
                        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        }
        .onAppear { reminders.start() }
        // Keep the notch open while the date popover (its own window) is up.
        .onChange(of: showingPicker) { _, showing in model.isShowingMenu = showing }
    }

    private var addBar: some View {
        NotchField(symbol: "plus.circle.fill", symbolTint: Theme.orange, placeholder: "Add a reminder — try \"water plants tomorrow 9am\"", text: $draft, font: .notch(12.5), height: 32, onSubmit: add) {
            if let pickedDate {
                Button {
                    withAnimation(Motion.animation(.micro, settings)) { self.pickedDate = nil }
                } label: {
                    HStack(spacing: 3) {
                        Text(dueLabel(pickedDate, hasTime: pickedHasTime))
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    }
                    .font(.notch(10.5, weight: .semibold))
                    .foregroundStyle(Theme.orange)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(Capsule().fill(Theme.orange.opacity(0.16)))
                }
                .buttonStyle(PressableStyle())
                .transition(.scale.combined(with: .opacity))
            }
            Menu {
                Button("Today") { pick(Calendar.current.startOfDay(for: Date()), time: false) }
                Button("This Evening") { pick(Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date(), time: true) }
                Button("Tomorrow") { pick(Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date(), time: false) }
                Button("This Weekend") { pick(nextWeekday(7), time: false) }
                Button("Next Week") { pick(nextWeekday(2), time: false) }
                Divider()
                Button("Pick a Date & Time…") { showingPicker = true }
            } label: {
                Text("Add Date…").font(.notch(11, weight: .semibold)).foregroundStyle(Theme.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
                DateTimePicker { date in
                    pick(date, time: true)
                    showingPicker = false
                }
            }
            Button("Add", action: add)
                .buttonStyle(PressableStyle(pressedScale: 0.92))
                .font(.notch(11, weight: .bold))
                .foregroundStyle(draft.isEmpty ? Theme.tertiary : Theme.orange)
                .disabled(draft.isEmpty)
        }
    }

    @ViewBuilder
    private var content: some View {
        if reminders.items.isEmpty {
            NotchEmptyState(symbol: "checklist.checked", title: reminders.isLoading ? "Loading…" : "All clear", message: reminders.isLoading ? nil : "Type a reminder above.")
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                    ForEach(reminders.items) { item in
                        ReminderRow(item: item)
                            .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity), removal: .opacity.combined(with: .scale(scale: 0.95))))
                    }
                }
                .padding(.bottom, 2)
                .animation(Motion.animation(.content, settings), value: reminders.items.map(\.id))
            }
        }
    }

    private func pick(_ date: Date, time: Bool) {
        withAnimation(Motion.animation(.micro, settings)) {
            pickedDate = date
            pickedHasTime = time
        }
    }

    private func nextWeekday(_ weekday: Int) -> Date {
        let cal = Calendar.current
        let next = cal.nextDate(after: Date(), matching: DateComponents(weekday: weekday), matchingPolicy: .nextTime) ?? Date()
        return cal.startOfDay(for: next)
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        do {
            try reminders.add(text, due: pickedDate, explicitHasTime: pickedHasTime)
            withAnimation(Motion.animation(.content, settings)) {
                draft = ""
                pickedDate = nil
            }
            Haptics.tap(settings)
        } catch {
            activities.show(.status(symbol: "exclamationmark.triangle.fill", text: "Can't add", tint: .orange), duration: 2)
        }
    }
}

func dueLabel(_ date: Date, hasTime: Bool) -> String {
    let cal = Calendar.current
    var day: String
    if cal.isDateInToday(date) {
        day = "Today"
    } else if cal.isDateInTomorrow(date) {
        day = "Tomorrow"
    } else if cal.isDateInYesterday(date) {
        day = "Yesterday"
    } else if let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day, days > 0, days < 7 {
        day = date.formatted(.dateTime.weekday(.wide))
    } else {
        day = date.formatted(.dateTime.day().month(.abbreviated))
    }
    if hasTime { day += ", " + date.formatted(date: .omitted, time: .shortened) }
    return day
}

private struct ReminderRow: View {
    let item: RemindersService.Item
    @Environment(RemindersService.self) private var reminders
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Button {
                withAnimation(Motion.animation(.micro, settings)) { reminders.toggle(item) }
                Haptics.tap(settings, .levelChange)
            } label: {
                CheckCircle(isOn: item.isCompleted, tint: item.color, size: 17)
            }
            .buttonStyle(PressableStyle(pressedScale: 0.8))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if item.isFlaggedHigh {
                        Text("!!!").font(.notch(11, weight: .heavy)).foregroundStyle(Theme.orange)
                    }
                    Text(item.title)
                        .font(.notch(12.5, weight: .medium))
                        .foregroundStyle(item.isCompleted ? Theme.tertiary : .white)
                        .strikethrough(item.isCompleted, color: Theme.tertiary)
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    if let due = item.due {
                        Text(dueLabel(due, hasTime: item.hasTime))
                            .foregroundStyle(item.isOverdue ? Theme.red : Theme.tertiary)
                    }
                    if !item.listName.isEmpty {
                        Text(item.listName).foregroundStyle(item.color.opacity(0.85))
                    }
                }
                .font(.notch(10))
                .lineLimit(1)
            }
            Spacer(minLength: 2)
            if hovering {
                Button { withAnimation(Motion.animation(.content, settings)) { reminders.delete(item) } } label: {
                    Image(systemName: "trash").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(PressableStyle())
                .help("Delete reminder")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(hovering ? Theme.cardHover : Theme.card))
        .trackingHover($hovering)
    }
}

/// A compact date-and-time picker for a popover.
struct DateTimePicker: View {
    let onPick: (Date) -> Void
    @State private var date = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.graphical)
                .labelsHidden()
            Button("Set") { onPick(date) }
                .keyboardShortcut(.defaultAction)
        }
        .padding(12)
    }
}
