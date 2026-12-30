import Foundation

/// The rules behind the commute page and its widget: a day's steps as trips there and back, what to say about
/// one, and the other ways you could go. Times are minutes after midnight, as in `RoutineResolver`.
enum OneCommute {
    enum Way: Equatable { case toWork, home, other }

    struct Trip: Equatable {
        struct Leg: Equatable {
            var id: String
            var title: String
            var kind: StepKind
            var start: Int
            var end: Int?
            /// Minutes to get to where it leaves.
            var walk: Int
            var isEstimate: Bool
            var timetableID: String?

            /// It leaves at its own time, so you have to be there.
            var isScheduled: Bool { [.shuttle, .vta, .caltrain, .bus].contains(kind) }
        }

        var way: Way
        var legs: [Leg]
        /// "Home", "Work", "Gym".
        var from: String
        var to: String
        var arrives: Int?

        /// The part the trip is named after: the train if there is one.
        var main: Leg? {
            legs.first { $0.kind == .caltrain } ?? legs.first { $0.isScheduled } ?? legs.first
        }

        var leaveBy: Int {
            guard let first = legs.first else { return 0 }
            return first.start - first.walk
        }
    }

    // MARK: Trips

    /// Travel between the other parts of the day. The last one goes home; one that ends at work goes to work.
    static func trips(in day: [RoutineResolver.Resolved]) -> [Trip] {
        var trips: [Trip] = []
        var index = 0
        while index < day.count {
            guard day[index].step.kind.isTransit else {
                index += 1
                continue
            }
            var stop = index
            while stop < day.count, day[stop].step.kind.isTransit { stop += 1 }
            let previous: RoutineResolver.Resolved? = index > 0 ? day[index - 1] : nil
            let next: RoutineResolver.Resolved? = stop < day.count ? day[stop] : nil
            let legs = day[index..<stop].map { leg($0) }
            var way = Way.other
            if next == nil { way = .home } else if next?.step.kind == .work { way = .toWork }
            trips.append(Trip(way: way, legs: legs,
                              from: previous.map { place($0.step) } ?? "Home",
                              to: next.map { place($0.step) } ?? "Home",
                              arrives: legs.last?.end ?? next?.start))
            index = stop
        }
        return trips
    }

    static func trips(for steps: [RoutineStep], overrides: [String: StepOverride] = [:],
                      timesFor: (String) -> [Int] = Timetables.times) -> [Trip] {
        trips(in: RoutineResolver.resolve(steps, overrides: overrides, timesFor: timesFor))
    }

    private static func leg(_ step: RoutineResolver.Resolved) -> Trip.Leg {
        Trip.Leg(id: step.step.id, title: step.step.title, kind: step.step.kind, start: step.start, end: step.end,
                 walk: step.step.isDeparture ? step.step.walkMinutes : 0, isEstimate: step.isEstimate,
                 timetableID: step.step.timetableID)
    }

    private static func place(_ step: RoutineStep) -> String {
        switch step.kind {
        case .work: return "Work"
        case .gym: return "Gym"
        default: return step.title
        }
    }

    /// The trip you're on, or the next one you still have to leave for.
    static func current(in trips: [Trip], at minute: Int, done: Set<String> = []) -> Trip? {
        trips.first { trip in
            guard let last = trip.legs.last, trip.legs.contains(where: { !done.contains($0.id) }) else { return false }
            return (trip.arrives ?? last.start + 30) > minute
        }
    }

    /// A time on a day, or the day after for one past midnight.
    static func date(_ minutes: Int, on day: Date) -> Date {
        let whole = Calendar.current.date(byAdding: .day, value: minutes / 1440, to: day) ?? day
        return ClockTime(minutes: minutes).on(whole)
    }

    // MARK: Words

    static func title(for way: Way?) -> String {
        switch way {
        case .toWork: return "Getting to work"
        case .home: return "Getting home"
        case .other: return "Getting around"
        case nil: return "Commute"
        }
    }

    enum Countdown: Equatable {
        case leaveBy(Int)
        case leaveIn(minutes: Int)
        case leaveNow
        case onTheWay(there: Int?)
    }

    /// The big number: a time while it's far off, minutes in the last hour. `minute` counts from midnight on
    /// the trip's day, so it's negative the day before.
    static func countdown(to trip: Trip, at minute: Int) -> Countdown {
        if let first = trip.legs.first, minute >= first.start { return .onTheWay(there: trip.arrives) }
        let left = trip.leaveBy - minute
        if left <= 0 { return .leaveNow }
        return left <= 60 ? .leaveIn(minutes: left) : .leaveBy(trip.leaveBy)
    }

    /// "Caltrain" from "Caltrain home" or "Caltrain to Sunnyvale".
    static func shortName(_ title: String) -> String {
        if title == OneWeekMix.headHome { return "On foot" }
        if title.hasSuffix(" home") { return String(title.dropLast(5)) }
        if let range = title.range(of: " to "), range.lowerBound > title.startIndex { return String(title[..<range.lowerBound]) }
        return title
    }

    /// ", on time" from live times, or nothing when there are none.
    static func status(delay: Int?) -> String {
        guard let delay else { return "" }
        if delay >= 2 { return ", \(delay) min late" }
        if delay <= -2 { return ", \(-delay) min early" }
        return ", on time"
    }

    /// The meal waiting at the end: "5 min after you get home".
    static func mealNote(minutesAfter: Int) -> String {
        if minutesAfter <= 0 { return "Waiting when you get home" }
        if minutesAfter < 60 { return "\(minutesAfter) min after you get home" }
        return "Plenty of time after you get home"
    }

    // MARK: Another way

    /// One way to make a trip.
    struct Choice: Equatable, Identifiable {
        enum Change: Equatable {
            case time(step: String, minutes: Int)
            case mode(CommuteMode)
        }

        var id: String
        var name: String
        var symbol: String
        /// When it departs, for rides that leave at their own time.
        var departs: Int?
        var isEstimate: Bool
        var leaveBy: Int
        var arrives: Int?
        var isOn: Bool
        var change: Change
    }

    /// The other departures on the timetable you're using, and the other ways of travelling you have times for.
    static func choices(for way: Way, steps: [RoutineStep], overrides: [String: StepOverride], mix: OneWeekMix) -> [Choice] {
        let all = trips(for: steps, overrides: overrides, timesFor: mix.times)
        guard let now = all.first(where: { $0.way == way }), let main = now.main else { return [] }
        let mode = OneWeekMix.mode(of: steps.filter { step in now.legs.contains { $0.id == step.id } }) ?? .remote
        var same = departures(of: now, steps: steps, overrides: overrides, times: mix.times)
        if same.isEmpty, let only = option(now, isOn: true, change: .time(step: main.id, minutes: main.start)) { same = [only] }
        guard way != .other, let travel = mix.travel(in: steps) else { return same }

        var list: [Choice] = []
        var placed = false
        for other in mix.modes where other != .remote {
            if other == mode {
                list += same
                placed = true
                continue
            }
            guard mix.knows(other), mix.leavesInTime(other, in: steps) || way == .toWork else { continue }
            let changed = way == .toWork ? mix.traveling(out: other, back: travel.back, in: steps)
                : mix.traveling(out: travel.out, back: other, in: steps)
            guard let trip = trips(for: changed, timesFor: mix.times).first(where: { $0.way == way }),
                  let found = option(trip, isOn: false, change: .mode(other)) else { continue }
            list.append(found)
        }
        return placed ? list : same + list
    }

    private static func option(_ trip: Trip, isOn: Bool, change: Choice.Change) -> Choice? {
        guard let main = trip.main else { return nil }
        let id: String
        switch change {
        case .time(let step, let minutes): id = step + "@" + String(minutes)
        case .mode(let mode): id = mode.rawValue
        }
        return Choice(id: id, name: shortName(main.title), symbol: main.kind.symbol,
                      departs: main.isScheduled ? main.start : nil, isEstimate: main.isEstimate,
                      leaveBy: trip.leaveBy, arrives: trip.arrives, isOn: isOn, change: change)
    }

    /// Going home: the usual one and the two after it. Going there: one either side of the usual one.
    private static func departures(of now: Trip, steps: [RoutineStep], overrides: [String: StepOverride],
                                   times: (String) -> [Int]) -> [Choice] {
        guard let main = now.main, let table = main.timetableID.map(times), !table.isEmpty else { return [] }
        var usual = overrides
        usual[main.id] = nil
        let base = trips(for: steps, overrides: usual, timesFor: times)
            .first { $0.way == now.way }?.legs.first { $0.id == main.id }?.start ?? main.start
        var picks: [Int] = [main.start]
        if now.way == .toWork, let earlier = table.last(where: { $0 < base }) { picks.append(earlier) }
        picks += table.filter { $0 >= base }.prefix(now.way == .toWork ? 2 : 3)
        return Set(picks).sorted().compactMap { minutes -> Choice? in
            var changed = usual
            changed[main.id] = StepOverride(time: minutes)
            guard let trip = trips(for: steps, overrides: changed, timesFor: times).first(where: { $0.way == now.way }),
                  var found = option(trip, isOn: minutes == main.start, change: .time(step: main.id, minutes: minutes)) else { return nil }
            // Picking a time makes it exact; keep the estimate mark on one the timetable didn't have.
            if minutes == main.start { found.isEstimate = main.isEstimate }
            return found
        }
    }

    // MARK: The week

    /// The way you travel most, so the grid can point out the days that differ.
    static func usualMode(_ week: [(out: CommuteMode, back: CommuteMode)?]) -> CommuteMode? {
        var counts: [CommuteMode: Int] = [:]
        for day in week.compactMap({ $0 }) {
            for mode in [day.out, day.back] where mode != .remote { counts[mode, default: 0] += 1 }
        }
        // Ties go to the first in the list, so it doesn't jump around.
        var best: CommuteMode?
        for mode in CommuteMode.allCases where counts[mode, default: 0] > (best.flatMap { counts[$0] } ?? 0) { best = mode }
        return best
    }

    /// "Days with a workout go home by Caltrain.", when they all do and other days don't.
    static func trainingNote(_ mix: OneWeekMix, train: String) -> String? {
        var trained: Set<CommuteMode> = []
        var rest: Set<CommuteMode> = []
        for weekday in 0..<7 {
            guard let day = mix.travel(on: weekday), day.back != .remote else { continue }
            if mix.training(on: weekday) != nil { trained.insert(day.back) } else { rest.insert(day.back) }
        }
        guard trained.count == 1, let mode = trained.first, mode != .shuttle, !rest.isEmpty, !rest.contains(mode) else { return nil }
        switch mode {
        case .train: return "Days with a workout go home by \(train)."
        case .bus: return "Days with a workout go home by bus."
        case .drive: return "Days with a workout go home by car."
        case .bike: return "Days with a workout go home by bike or on foot."
        case .shuttle, .remote: return nil
        }
    }

    /// The line you ride, as your own steps call it: "Caltrain".
    static func trainName(_ mix: OneWeekMix) -> String {
        let steps = mix.types.flatMap { mix.routines[$0.id] ?? [] }
        guard let title = steps.first(where: { $0.kind == .caltrain })?.title else { return "Train" }
        let name = shortName(title)
        return name.isEmpty || name.count > 12 ? "Train" : name
    }
}
