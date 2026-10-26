import Foundation

/// One part of a trip: a train, light rail, a bus, a shuttle, or a walk/drive/bike between them.
struct TripLeg: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var kind: StepKind = .caltrain
    var from: String = ""
    var to: String = ""
    /// Ride time.
    var minutes: Int = 20
    /// Minutes to get to this leg's stop before it leaves (walk from home, or the transfer).
    var transfer: Int = 5
    /// Stops for live and scheduled times (511), when picked.
    var route: TransitRoute? = nil

    /// Trains, light rail, buses and shuttles run on a timetable; walking, driving and biking don't.
    var usesTimetable: Bool { [.caltrain, .vta, .bus, .shuttle].contains(kind) }

    var title: String {
        let place = to.isEmpty ? "" : " to " + to
        switch kind {
        case .caltrain: return (route?.isCaltrain == false ? "Train" : "Caltrain") + place
        case .vta: return (route.map { Transit511.Agency.named($0.agency).name } ?? "VTA") + place
        case .bus: return (route.map { Transit511.Agency.named($0.agency).name } ?? "Bus") + place
        case .shuttle: return "Shuttle" + place
        case .walk: return "Walk" + place
        case .drive: return "Drive" + place
        case .bike: return "Bike" + place
        default: return kind.title + place
        }
    }

    /// The same leg the other way.
    var reversed: TripLeg {
        TripLeg(kind: kind, from: to, to: from, minutes: minutes, transfer: transfer, route: route?.reversed)
    }
}

/// How a trip lines up with the rest of the day.
enum TripDirection: String, Codable, CaseIterable, Identifiable {
    /// Work backwards so you get to the next step (work) on time.
    case arriveBy
    /// Leave when the step before ends (work), catching the next departure at each stop.
    case leaveAfter
    var id: String { rawValue }

    var title: String {
        switch self {
        case .arriveBy: return "Get there in time"
        case .leaveAfter: return "Leave after"
        }
    }
}

/// Turns a list of legs into routine steps (and a timetable per transit leg).
enum TripPlanner {
    struct Plan {
        var steps: [RoutineStep]
        var timetables: [Timetable]
    }

    /// `anchor`: for arriveBy, when you need to be there (used only when nothing follows the trip);
    /// for leaveAfter, when you leave (used only when nothing comes before it).
    static func build(_ legs: [TripLeg], direction: TripDirection, anchor: Int) -> Plan {
        var steps: [RoutineStep] = []
        var tables: [Timetable] = []
        // Rough start times, so the trip makes sense even on its own.
        var rough: [Int] = []
        switch direction {
        case .arriveBy:
            var t = anchor
            for leg in legs.reversed() {
                t -= leg.minutes
                rough.insert(t, at: 0)
                t -= leg.transfer
            }
        case .leaveAfter:
            var t = anchor
            for leg in legs {
                t += leg.transfer
                rough.append(t)
                t += leg.minutes
            }
        }

        for (i, leg) in legs.enumerated() {
            var tableID: String? = nil
            if leg.usesTimetable {
                let table = Timetable(id: UUID().uuidString, name: timetableName(leg), route: leg.route)
                tables.append(table)
                tableID = table.id
            }
            var step = RoutineStep(id: UUID().uuidString, title: leg.title, kind: leg.kind, time: rough[i],
                                   timetableID: tableID, duration: leg.minutes, walkMinutes: leg.transfer,
                                   isDeparture: true, note: leg.from.isEmpty ? "" : "From " + leg.from)
            switch direction {
            case .arriveBy:
                step.timing = .inTimeForNext
                // Time between getting off and the next leg leaving (its own transfer).
                step.gap = i + 1 < legs.count ? legs[i + 1].transfer : 0
            case .leaveAfter:
                if leg.usesTimetable {
                    step.timing = .firstAfter
                    step.readyAfterPrevious = true
                } else {
                    step.timing = .afterPrevious
                    step.gap = leg.transfer
                    step.walkMinutes = 0
                }
            }
            steps.append(step)
        }
        return Plan(steps: steps, timetables: tables)
    }

    static func timetableName(_ leg: TripLeg) -> String {
        let agency = leg.route.map { Transit511.Agency.named($0.agency).name } ?? leg.kind.title
        let from = leg.from.isEmpty ? "?" : leg.from
        let to = leg.to.isEmpty ? "?" : leg.to
        return agency + ": " + from + " → " + to
    }

    /// The way back: legs in reverse order, each one flipped. Transfer times belong to the stop between
    /// two legs, so each one moves to the leg that now leaves from that stop (the first leg gets none).
    static func returnTrip(_ legs: [TripLeg]) -> [TripLeg] {
        let flipped = Array(legs.reversed())
        return flipped.enumerated().map { i, leg in
            var back = leg.reversed
            back.transfer = i == 0 ? 0 : flipped[i - 1].transfer
            return back
        }
    }

    /// Where the new steps go: a trip to work goes before the first work step, a trip home after the last.
    static func insertionIndex(in steps: [RoutineStep], direction: TripDirection) -> Int {
        switch direction {
        case .arriveBy:
            return steps.firstIndex { $0.kind == .work } ?? 0
        case .leaveAfter:
            return (steps.lastIndex { $0.kind == .work }).map { $0 + 1 } ?? steps.count
        }
    }

    /// The routine without its travel on one side of work: before the first Work step (the way there)
    /// or after the last one (the way home). Used when a found route replaces the old one.
    static func removingTravel(from steps: [RoutineStep], direction: TripDirection) -> [RoutineStep] {
        guard let first = steps.firstIndex(where: { $0.kind == .work }),
              let last = steps.lastIndex(where: { $0.kind == .work }) else { return steps }
        return steps.enumerated().filter { i, step in
            guard step.kind.isTransit else { return true }
            switch direction {
            case .arriveBy: return i > first
            case .leaveAfter: return i < last
            }
        }.map(\.element)
    }

    /// Starting legs for the common Bay Area pattern: Caltrain plus VTA at the work end.
    static func template(_ direction: TripDirection, home: String, station: String, office: String) -> [TripLeg] {
        let train = TripLeg(kind: .caltrain, from: home, to: station, minutes: 45, transfer: 10,
                            route: TransitRoute(agency: Transit511.Agency.caltrain.id, from: home, to: station))
        let light = TripLeg(kind: .vta, from: station, to: office, minutes: 15, transfer: 4,
                            route: TransitRoute(agency: Transit511.Agency.vta.id, from: station, to: office))
        switch direction {
        case .arriveBy: return [train, light]
        case .leaveAfter: return [light.reversed, train.reversed]
        }
    }
}

/// Work hours as the routines have them.
enum CommuteTimes {
    static func workEnd(in steps: [RoutineStep]) -> Int? {
        steps.first { $0.kind == .work }?.endTime
    }

    /// When work usually ends (the first routine with a Work end time), else 5:00 PM.
    static var workEnd: Int {
        for type in DayType.allCases {
            if let end = workEnd(in: Routines.steps(for: type)) { return end }
        }
        return 17 * 60
    }

    /// The next day you'd commute (today if it's a weekday and work hasn't started), at a time of day.
    static func nextCommute(at minutes: Int, now: Date = .now, calendar: Calendar = .current) -> Date {
        var day = calendar.startOfDay(for: now)
        let nowMinutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        if nowMinutes >= minutes { day = calendar.date(byAdding: .day, value: 1, to: day) ?? day }
        while calendar.isDateInWeekend(day) {
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        }
        return calendar.date(byAdding: .minute, value: minutes, to: day) ?? day
    }
}
