#if os(iOS)
import SwiftUI
import SwiftData
import EventKit

/// One event: yours, or one from your calendar.
struct OneEventPage: View {
    /// The timeline block's id, so the page follows changes and never holds on to something deleted.
    let blockID: String
    let day: Date

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("remindersOn") private var remindersOn = false
    @State private var editing = false
    @State private var stepEdit: StepDayEdit?

    var body: some View {
        OneScope { data in page(data) }
            .sheet(item: $stepEdit) { edit in StepDayEditor(edit: edit) }
    }

    private func page(_ data: OneData) -> some View {
        let block = data.blocks(on: day).first { $0.id == blockID }
        let event = data.events.first { $0.id == block?.eventID }
        return OnePage("") {
            if let block {
                hero(block, event, data)
                if block.calendarTitle != nil {
                    calendarRows(block)
                } else if let event {
                    ownRows(event)
                } else {
                    otherRows(block)
                }
            } else {
                OneNote("This isn’t in your day any more.")
            }
        }
        .onChange(of: block == nil) { _, isGone in if isGone { dismiss() } }
        .sheet(isPresented: $editing) {
            if let event { EventEditor(event: event, defaultDay: day) }
        }
    }

    private func hero(_ block: TimelineBlock, _ event: CustomEvent?, _ data: OneData) -> some View {
        OneHeroCard(fill: Palette.spotEvent) {
            Text(block.title)
                .font(.daily(size: 34, weight: .bold))
                .tracking(-1)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(when(block, data.now)).font(.daily(size: 17)).padding(.top, 4)
            if let from = source(block, event) {
                Text(from).font(.daily(size: 15)).opacity(0.9).padding(.top, 12)
            }
        }
    }

    private func when(_ block: TimelineBlock, _ now: Date) -> String {
        var text = OneAdd.dayName(day, now: now) + ", " + time(block.start)
        if let end = block.end { text += " to " + time(end) }
        return text
    }

    private func source(_ block: TimelineBlock, _ event: CustomEvent?) -> String? {
        if let calendar = block.calendarTitle { return calendar.isEmpty ? "From your calendar" : "From your \(calendar) calendar" }
        guard let event, event.repeats != .none else { return nil }
        return "Repeats " + event.repeats.title.lowercased()
    }

    // MARK: From your calendar

    @ViewBuilder
    private func calendarRows(_ block: TimelineBlock) -> some View {
        let invite = Invite.find(block, on: day)
        let call = OneDayList.callLink(in: [invite.link, invite.location, invite.notes])
        // A location that's only a link isn't a place to show.
        let hasPlace = !invite.location.isEmpty && !invite.location.contains("://")
        if call != nil || hasPlace {
            OneCard {
                if let call {
                    button("Join the call", detail: "From the invite", symbol: "phone") { openURL(call) }
                }
                if hasPlace {
                    if call != nil { OneDivider() }
                    place(invite.location, detail: "From the invite")
                }
            }
        }
        notes(invite.notes)
        OneCard {
            button("Open in Calendar", symbol: "calendar") { Platform.openCalendar(at: block.start) }
            OneDivider()
            NavigationLink { OneCalendarsPage() } label: {
                OneRow("Choose calendars", detail: "Hide a calendar from Daily", symbol: "xmark")
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Yours

    @ViewBuilder
    private func ownRows(_ event: CustomEvent) -> some View {
        OneCard {
            if !event.location.isEmpty {
                place(event.location, detail: "Open in Maps")
                OneDivider()
            }
            if !event.link.isEmpty, let url = URL(string: event.link) {
                button("Open in " + EventImporter.sourceName(for: event.link), detail: "The invite", symbol: "ticket") { openURL(url) }
                OneDivider()
            }
            OneSwitch("Remind me",
                      detail: remindersOn ? "\(MySchedule.reminderLeadMinutes) minutes before" : "Reminders are off in Settings",
                      symbol: "bell", isOn: Binding(get: { event.remind }, set: { event.remind = $0 }))
        }
        notes(event.note)
        OneCard {
            button("Edit", detail: "Time, repeat, notes or delete", symbol: "pencil") { editing = true }
        }
    }

    // MARK: Part of your routine

    @ViewBuilder
    private func otherRows(_ block: TimelineBlock) -> some View {
        notes(block.subtitle)
        OneCard {
            if block.id == "prep" {
                NavigationLink { OnePlanPage(weeksAhead: 1) } label: {
                    OneRow("Plan the week", detail: "What you’ll cook and buy", symbol: "calendar")
                }
                .buttonStyle(.plain)
                OneDivider()
                NavigationLink { OneDayTimesPage() } label: {
                    OneRow("Change the time", symbol: "clock")
                }
                .buttonStyle(.plain)
            } else {
                button("Change or skip it", detail: "Just this day", symbol: "clock") {
                    stepEdit = StepDayEdit(block: block, day: day)
                }
            }
        }
    }

    // MARK: Pieces

    private func button(_ title: String, detail: String? = nil, symbol: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { OneRow(title, detail: detail, symbol: symbol) }.buttonStyle(.plain)
    }

    private func place(_ name: String, detail: String) -> some View {
        button(name, detail: detail, symbol: "mappin.and.ellipse") {
            if let url = MapsApp.url(for: .current, name: name, address: "", latitude: nil, longitude: nil) { openURL(url) }
        }
    }

    @ViewBuilder
    private func notes(_ text: String) -> some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            OneCard {
                OneNote(trimmed).textSelection(.enabled).padding(.vertical, 10)
            }
        }
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// What the calendar knows about an event beyond its name and time.
private struct Invite {
    var location = ""
    var notes = ""
    var link = ""

    static func find(_ block: TimelineBlock, on day: Date) -> Invite {
        let sync = CalendarSync.shared
        let key = DayKey.of(Calendar.current.startOfDay(for: day))
        guard let item = sync.items(on: day).first(where: { "cal-" + $0.id + "-" + key == block.id }) else { return Invite() }
        var invite = Invite(location: item.location)
        // `CalendarItem.id` is the calendar's own id, a dash, and when it starts.
        guard let dash = item.id.lastIndex(of: "-") else { return invite }
        let id = String(item.id[..<dash])
        if let source = sync.store.calendarItem(withIdentifier: id) {
            invite.notes = source.notes ?? ""
            invite.link = source.url?.absoluteString ?? ""
        }
        return invite
    }
}
#endif
