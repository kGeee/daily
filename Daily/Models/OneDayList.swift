import Foundation

/// The rules behind "Your Tuesday": what's done, what's on now, what's left, and the free time between.
enum OneDayList {
    /// Less than this between two things isn't worth marking.
    static let shortest: TimeInterval = 30 * 60

    struct Gap: Equatable, Identifiable {
        var start: Date
        var end: Date
        var id: Date { start }
        var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    enum Entry: Equatable, Identifiable {
        case item(OneThing.Item)
        case gap(Gap)

        var id: String {
            switch self {
            case .item(let item): return item.id
            case .gap(let gap): return "gap-\(Int(gap.start.timeIntervalSinceReferenceDate))"
            }
        }
    }

    struct Day: Equatable {
        /// Checked off, logged, or over.
        var done: [OneThing.Item]
        /// What you're in right now; nil when you're free.
        var now: OneThing.Item?
        var rest: [OneThing.Item]
    }

    /// A ride starts when you walk out the door.
    static func begins(_ item: OneThing.Item) -> Date {
        item.kind == .ride ? min(item.leaveBy ?? item.start, item.start) : item.start
    }

    // MARK: The list

    /// Meals and workouts nobody checked off stay in the list, so they can still be ticked.
    static func split(_ items: [OneThing.Item], at now: Date) -> Day {
        // Getting up and winding down aren't things you finish: they just go once they're over.
        let all = items.filter { $0.done || $0.kind != .quiet || $0.end > now }.sorted { $0.start < $1.start }
        let done = all.filter { $0.done || (!$0.isTask && $0.end <= now) }
        let open = all.filter { item in !done.contains { $0.id == item.id } }
        let current = open
            .filter { $0.kind != .meal && $0.kind != .quiet && begins($0) <= now && $0.end > now }
            .max { a, b in a.start != b.start ? a.start < b.start : a.end > b.end }
        return Day(done: done, now: current, rest: open.filter { $0.id != current?.id })
    }

    /// When the free time you're in ends.
    static func freeUntil(_ day: Day, now: Date) -> Date? {
        day.rest.filter { $0.kind != .quiet }.map(begins).filter { $0 > now }.min()
    }

    /// What's left, with the free time still to come marked. The free time you're in is on the card above.
    static func entries(_ day: Day, now: Date) -> [Entry] {
        var result: [Entry] = []
        var busyUntil: Date? = day.now?.end
        for item in day.rest {
            let start = begins(item)
            if let from = busyUntil, from > now, start.timeIntervalSince(from) >= shortest {
                result.append(.gap(Gap(start: from, end: start)))
            }
            result.append(.item(item))
            // Nothing is offered as free right after getting up or once you're winding down.
            busyUntil = item.kind == .quiet ? nil : max(busyUntil ?? item.end, item.end)
        }
        return result
    }

    // MARK: Open spots, for adding something

    /// What's ahead with the open spots between, starting at the next quarter of an hour.
    static func openSpots(_ items: [OneThing.Item], from now: Date) -> [Entry] {
        let ahead = items.filter { !$0.done && $0.end > now }.sorted { begins($0) < begins($1) }
        var result: [Entry] = []
        var busyUntil: Date? = nextQuarter(now)
        for item in ahead {
            let start = begins(item)
            // The night before you get up isn't an open spot.
            if item.id != "wake", let from = busyUntil, start.timeIntervalSince(from) >= shortest {
                result.append(.gap(Gap(start: from, end: start)))
            }
            result.append(.item(item))
            busyUntil = item.kind == .quiet ? nil : max(busyUntil ?? item.end, item.end)
        }
        return result
    }

    static func nextQuarter(_ date: Date) -> Date {
        let quarter: Double = 15 * 60
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / quarter).rounded(.up) * quarter)
    }

    /// "Morning is open".
    static func spotName(_ start: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: start) {
        case ..<12: return "Morning is open"
        case 12..<17: return "Afternoon is open"
        default: return "Evening is open"
        }
    }

    // MARK: Words

    /// "45 min", "1 h", "1 h 15 min".
    static func length(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// The quiet line under a name. `hasEnd` is false for an event you gave no end time.
    static func detail(_ item: OneThing.Item, protein: Int? = nil, isPlanned: Bool = true, isEatingOut: Bool = false,
                       lifts: Int = 0, hasEnd: Bool = true, fromCalendar: Bool = false) -> String {
        switch item.kind {
        case .meal:
            if isEatingOut { return "Log it when you’ve ordered" }
            guard isPlanned else { return "Nothing planned yet" }
            return protein.map { "\($0) g protein" } ?? "Planned"
        case .workout:
            let time = length(max(Int(item.end.timeIntervalSince(item.start) / 60), 0))
            if lifts == 0 { return time }
            return (lifts == 1 ? "1 lift, " : "\(lifts) lifts, ") + time
        case .ride:
            return "Leave by " + clock(item.leaveBy ?? item.start)
        case .work:
            return "Until " + clock(item.end)
        case .event:
            if hasEnd { return "Until " + clock(item.end) + (fromCalendar ? ", from your calendar" : "") }
            return fromCalendar ? "From your calendar" : item.detail
        case .quiet:
            return item.id == "wind" ? "Bed by " + MySchedule.bedtime.label : ""
        }
    }

    /// "Then a 5 minute break. Next up is Chicken curry at 12:15 PM."
    static func focusNote(phase: Pomodoro.Phase, round: Int, settings: Pomodoro.Settings, next: OneThing.Item?) -> String {
        let after = Pomodoro.next(after: phase, round: round, settings: settings)
        var text = phase == .focus ? "Then a \(settings.minutes(for: after.phase)) minute break." : "Then round \(after.round)."
        if let next { text += " Next up is " + next.title + " at " + clock(next.start) + "." }
        return text
    }

    private static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    // MARK: Small sums

    /// Which slice of the day it is, for `DaySlices`.
    static func slice(_ items: [OneThing.Item], at now: Date) -> Int {
        let workout = items.first { $0.kind == .workout }.map { (start: $0.start, end: $0.end) }
        let work = items.first { $0.kind == .work }?.start ?? MySchedule.workStart.on(now)
        return min(OneThing.slice(at: now, workStart: work, lunch: MySchedule.lunch.on(now),
                                  dinner: MySchedule.dinner.on(now), workout: workout, finished: false), 5)
    }

    /// How long an event is when you pick its end. An end before the start is the next day.
    static func minutes(from start: Date, to end: Date, calendar: Calendar = .current) -> Int {
        func ofDay(_ date: Date) -> Int {
            calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }
        let length = (ofDay(end) - ofDay(start) + 1440) % 1440
        return length == 0 ? 1440 : length
    }

    /// The same timer with more time on it.
    static func longer(_ timer: Pomodoro.Active, by seconds: TimeInterval) -> Pomodoro.Active {
        var copy = timer
        copy.planned += seconds
        copy.end = copy.end.addingTimeInterval(seconds)
        copy.pausedRemaining = copy.pausedRemaining.map { $0 + seconds }
        return copy
    }

    /// The video call in an invite's notes, place or link.
    static func callLink(in texts: [String]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
                     "facetime.apple.com", "whereby.com"]
        guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts {
            for found in finder.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)) {
                guard let url = found.url, url.scheme == "https", let host = url.host?.lowercased() else { continue }
                if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }
}
