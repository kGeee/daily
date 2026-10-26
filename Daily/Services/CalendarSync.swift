import Foundation
import EventKit
import Observation

// MARK: - Pure rules (tested without a calendar)

/// A calendar event reduced to what the timeline needs.
struct CalendarItem: Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String
    var calendarTitle: String
}

/// Turns calendar events into timeline blocks.
enum CalendarBlocks {
    /// A rough category from the title, so a "Dinner with Sam" invite is green and "Flight to NYC" is blue.
    static func category(for title: String) -> BlockCategory {
        let t = title.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        if has(["gym", "workout", "run ", "running", "yoga", "pilates", "climb", "lift", "spin", "swim", "tennis", "soccer", "basketball"]) { return .gym }
        if has(["lunch", "dinner", "breakfast", "brunch", "coffee", "drinks", "happy hour", "restaurant", "reservation"]) { return .food }
        if has(["flight", "train", "drive", "pickup", "pick up", "airport", "uber", "commute"]) { return .commute }
        if has(["standup", "stand-up", "sync", "1:1", "meeting", "interview", "review", "call", "zoom", "meet"]) { return .work }
        if has(["sleep", "nap", "bed"]) { return .sleep }
        return .general
    }

    static func symbol(for category: BlockCategory) -> String {
        switch category {
        case .gym: return "dumbbell.fill"
        case .food: return "fork.knife"
        case .commute: return "car.fill"
        case .work: return "briefcase.fill"
        case .sleep: return "moon.fill"
        case .general: return "calendar"
        }
    }

    /// Timed events on a day, clipped to that day (all-day events are left out; see `allDay`).
    static func blocks(_ items: [CalendarItem], on day: Date, calendar: Calendar = .current) -> [TimelineBlock] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return items.filter { !$0.isAllDay && $0.end > start && $0.start < end }.map { item in
            let category = category(for: item.title)
            let begin = max(item.start, start)
            let finish = min(item.end, end)
            return TimelineBlock(id: "cal-" + item.id + "-" + DayKey.of(start), start: begin,
                                 end: finish > begin ? finish : nil, title: item.title,
                                 subtitle: item.location.isEmpty ? item.calendarTitle : item.location,
                                 category: category, symbol: symbol(for: category),
                                 calendarTitle: item.calendarTitle)
        }
    }

    /// A timed event that overlaps a window (e.g. a meeting that runs into when you need to leave).
    static func clash(_ items: [CalendarItem], from start: Date, to end: Date) -> CalendarItem? {
        items.filter { !$0.isAllDay && $0.start < end && $0.end > start }.min { $0.start < $1.start }
    }

    /// Titles of all-day events on a day (birthdays, holidays, trips).
    static func allDay(_ items: [CalendarItem], on day: Date, calendar: Calendar = .current) -> [String] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return items.filter { $0.isAllDay && $0.end > start && $0.start < end }.map(\.title)
    }
}

/// How Daily's own events are written to the "Daily" calendar.
enum CalendarPush {
    static let scheme = "daily"

    /// A short, stable fingerprint of what's written, so unchanged events aren't rewritten.
    static func signature(title: String, note: String, location: String, start: Date, minutes: Int, repeats: String) -> String {
        let text = [title, note, location, String(Int(start.timeIntervalSince1970)), String(minutes), repeats].joined(separator: "|")
        var hash: UInt64 = 5381
        for byte in text.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return String(hash, radix: 16)
    }

    static func signature(of event: CustomEvent) -> String {
        signature(title: event.title, note: event.note, location: event.location, start: event.start,
                  minutes: event.durationMinutes, repeats: event.repeatRaw)
    }

    /// The link stored on the calendar event: daily://event/<id>?v=<signature>.
    static func url(id: UUID, signature: String) -> URL? {
        URL(string: "\(scheme)://event/\(id.uuidString)?v=\(signature)")
    }

    static func parse(_ url: URL?) -> (id: String, signature: String)? {
        guard let url, url.scheme == scheme, url.host == "event" else { return nil }
        let id = url.lastPathComponent
        guard UUID(uuidString: id) != nil else { return nil }
        let sig = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value ?? ""
        return (id, sig)
    }

    /// Whether an event has anything to show between these dates.
    static func inWindow(start: Date, repeats: EventRepeat, from: Date, to: Date) -> Bool {
        guard start <= to else { return false }
        return repeats != .none || start >= from
    }

    static func rule(for repeats: EventRepeat) -> EKRecurrenceRule? {
        switch repeats {
        case .none: return nil
        case .daily: return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        case .biweekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil)
        case .monthly: return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)
        case .weekdays:
            let days: [EKRecurrenceDayOfWeek] = [EKWeekday.monday, .tuesday, .wednesday, .thursday, .friday]
                .map { EKRecurrenceDayOfWeek($0) }
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil,
                                    monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
        }
    }
}

// MARK: - The calendar on this device

/// Your calendars (iCloud, Google, Outlook… whatever is added on this device) in and out of Daily:
/// events from the calendars you pick show on the timeline, and Daily's own events can be written
/// to a "Daily" calendar so they show up everywhere else.
@Observable
final class CalendarSync {
    static let shared = CalendarSync()

    static let showKey = "pref.calendarShow"
    static let hiddenKey = "pref.calendarHidden"
    static let pushKey = "pref.calendarPush"
    static let dailyCalendarKey = "pref.dailyCalendarID"
    static let dailyCalendarTitle = "Daily"

    @ObservationIgnored let store = EKEventStore()
    /// Goes up whenever the calendars change, so views that read events redraw.
    private(set) var revision = 0
    @ObservationIgnored private var cache: [String: [CalendarItem]] = [:]
    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                          queue: .main) { [weak self] _ in
            self?.changed()
        }
    }

    func changed() {
        lock.withLock { cache = [:] }
        revision += 1
    }

    static var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var wasDenied: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        return status == .denied || status == .restricted
    }

    var isShowing: Bool { UserDefaults.standard.bool(forKey: Self.showKey) && Self.hasAccess }
    var isPushing: Bool { UserDefaults.standard.bool(forKey: Self.pushKey) && Self.hasAccess }

    func requestAccess() async -> Bool {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        await MainActor.run { changed() }
        return granted
    }

    // MARK: Which calendars

    static var hiddenIDs: Set<String> {
        Set((UserDefaults.standard.string(forKey: hiddenKey) ?? "").split(separator: ",").map(String.init))
    }

    static func setHidden(_ id: String, _ hidden: Bool) {
        var ids = hiddenIDs
        if hidden { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(ids.sorted().joined(separator: ","), forKey: hiddenKey)
        shared.changed()
    }

    /// Every event calendar, grouped by account, minus the one Daily writes to.
    func calendars() -> [EKCalendar] {
        guard Self.hasAccess else { return [] }
        let dailyID = UserDefaults.standard.string(forKey: Self.dailyCalendarKey)
        return store.calendars(for: .event)
            .filter { $0.calendarIdentifier != dailyID }
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    // MARK: Reading

    /// Events on a day from the calendars you picked (cached until the calendar changes).
    func items(on day: Date) -> [CalendarItem] {
        guard isShowing else { return [] }
        let start = Calendar.current.startOfDay(for: day)
        let key = DayKey.of(start)
        if let cached = lock.withLock({ cache[key] }) { return cached }
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }

        let hidden = Self.hiddenIDs
        let shown = calendars().filter { !hidden.contains($0.calendarIdentifier) }
        var items: [CalendarItem] = []
        if !shown.isEmpty {
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: shown)
            items = store.events(matching: predicate)
                .filter { $0.status != .canceled }
                .map { event in
                    CalendarItem(id: (event.calendarItemIdentifier) + "-" + String(Int(event.startDate.timeIntervalSince1970)),
                                 title: event.title ?? "Busy", start: event.startDate, end: event.endDate,
                                 isAllDay: event.isAllDay, location: event.location ?? "",
                                 calendarTitle: event.calendar?.title ?? "")
                }
        }
        lock.withLock { cache[key] = items }
        return items
    }

    func blocks(on day: Date) -> [TimelineBlock] {
        CalendarBlocks.blocks(items(on: day), on: day)
    }

    func allDay(on day: Date) -> [String] {
        CalendarBlocks.allDay(items(on: day), on: day)
    }

    // MARK: Writing Daily's events

    /// The calendar Daily writes to, made in iCloud (or on the device) the first time.
    private func dailyCalendar() -> EKCalendar? {
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: Self.dailyCalendarKey), let found = store.calendar(withIdentifier: id) {
            return found
        }
        if let found = store.calendars(for: .event).first(where: {
            $0.title == Self.dailyCalendarTitle && $0.allowsContentModifications
        }) {
            defaults.set(found.calendarIdentifier, forKey: Self.dailyCalendarKey)
            return found
        }
        let candidates = [
            store.sources.first { $0.sourceType == .calDAV && $0.title.lowercased().contains("icloud") },
            store.defaultCalendarForNewEvents?.source,
            store.sources.first { $0.sourceType == .local }
        ].compactMap { $0 }
        for source in candidates {
            let calendar = EKCalendar(for: .event, eventStore: store)
            calendar.title = Self.dailyCalendarTitle
            calendar.source = source
            if (try? store.saveCalendar(calendar, commit: true)) != nil {
                defaults.set(calendar.calendarIdentifier, forKey: Self.dailyCalendarKey)
                return calendar
            }
        }
        return nil
    }

    /// Makes the "Daily" calendar match your Daily events: adds new ones, rewrites changed ones and
    /// removes deleted ones. Events are matched by a daily:// link, so the iPhone and Mac don't duplicate them.
    @MainActor
    func push(_ events: [CustomEvent], now: Date = .now) {
        guard isPushing, let target = dailyCalendar() else { return }
        let cal = Calendar.current
        guard let from = cal.date(byAdding: .day, value: -60, to: now),
              let to = cal.date(byAdding: .day, value: 400, to: now) else { return }

        var written: [String: (event: EKEvent, signature: String)] = [:]
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: [target])
        for event in store.events(matching: predicate) {
            guard let link = CalendarPush.parse(event.url) else { continue }
            if let seen = written[link.id], seen.event.startDate <= event.startDate { continue }
            written[link.id] = (event, link.signature)
        }

        var keep = Set<String>()
        for event in events where CalendarPush.inWindow(start: event.start, repeats: event.repeats, from: from, to: to) {
            let id = event.id.uuidString
            keep.insert(id)
            let signature = CalendarPush.signature(of: event)
            if let existing = written[id] {
                if existing.signature == signature { continue }
                try? store.remove(existing.event, span: .futureEvents, commit: false)
            }
            let item = EKEvent(eventStore: store)
            item.calendar = target
            item.title = event.title
            item.startDate = event.start
            item.endDate = event.start.addingTimeInterval(Double(max(event.durationMinutes, 15)) * 60)
            item.location = event.location.isEmpty ? nil : event.location
            item.notes = event.note.isEmpty ? nil : event.note
            item.url = CalendarPush.url(id: event.id, signature: signature)
            if let rule = CalendarPush.rule(for: event.repeats) { item.addRecurrenceRule(rule) }
            try? store.save(item, span: .futureEvents, commit: false)
        }
        for (id, existing) in written where !keep.contains(id) {
            try? store.remove(existing.event, span: .futureEvents, commit: false)
        }
        try? store.commit()
    }

    /// Takes Daily's events back out of your calendar (when you turn writing off).
    @MainActor
    func removeDailyCalendar() {
        guard Self.hasAccess, let id = UserDefaults.standard.string(forKey: Self.dailyCalendarKey),
              let calendar = store.calendar(withIdentifier: id) else { return }
        try? store.removeCalendar(calendar, commit: true)
        UserDefaults.standard.removeObject(forKey: Self.dailyCalendarKey)
    }
}
