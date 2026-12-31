import Foundation

/// What fills the top of Today: one thing at a time.
///
/// Work, a meeting or a ride holds the spot until 15 minutes before a meal or workout. A meeting or a
/// ride keeps it even then, and the meal waits on the thin line above, where it can still be logged.
enum OneThing {
    /// Settings → Today.
    static let onKey = "pref.oneThing"
    static let commuteKey = "pref.today.commute"
    static let waterKey = "pref.today.water"
    static let caloriesKey = "pref.today.calories"
    /// The live countdown and your calendar.
    static let nowKey = "pref.today.now"
    static let stepsKey = "pref.today.steps"
    static let sleepKey = "pref.today.sleep"
    static let photoKey = "pref.today.photo"

    enum Kind: Equatable { case work, event, ride, meal, workout, quiet }

    struct Item: Identifiable, Equatable {
        var id: String
        var title: String
        var detail: String = ""
        var start: Date
        var end: Date
        /// When to walk out the door, for rides.
        var leaveBy: Date? = nil
        var kind: Kind
        var symbol: String
        var done: Bool = false

        /// Something you do and check off, rather than something you're in.
        var isTask: Bool { kind == .meal || kind == .workout }
    }

    enum Big: Equatable {
        /// A meal or workout with its picture and one button.
        case task(Item)
        /// What you're in: work, a meeting or a ride.
        case on(Item)
        case free(until: Date?)
        case dayDone
    }

    /// The thin line above the big spot.
    enum Line: Equatable {
        case now(Item)
        case free(until: Date?)
        case next(Item)
        case waiting(Item)
    }

    struct Spot: Equatable {
        var big: Big
        var line: Line?
    }

    /// A meal or workout takes over this long before it starts.
    static let early: TimeInterval = 15 * 60

    /// When a meal or workout nobody checked off stops asking.
    static func lapses(_ item: Item) -> Date {
        item.kind == .meal ? item.start.addingTimeInterval(3 * 3600) : item.end.addingTimeInterval(3600)
    }

    /// A ride starts when you walk out the door, not when it departs.
    private static func begins(_ item: Item) -> Date {
        item.kind == .ride ? min(item.leaveBy ?? item.start, item.start) : item.start
    }

    static func spot(at now: Date, items: [Item]) -> Spot {
        let open = items.filter { !$0.done && $0.kind != .quiet }
        let tasks = open.filter { $0.isTask && lapses($0) > now }
        // If two are due (lunch never got logged and now it's gym time), the later one wins.
        let due = tasks.filter { $0.start.addingTimeInterval(-early) <= now }.max { $0.start < $1.start }
        let current = open
            .filter { !$0.isTask && begins($0) <= now && $0.end > now }
            .max { a, b in a.start != b.start ? a.start < b.start : a.end > b.end }
        let next = open.filter { $0.start > now && $0.id != current?.id }.min { $0.start < $1.start }
        let freeUntil = next.map(begins)

        if let due {
            if let current, current.kind == .event || current.kind == .ride {
                return Spot(big: .on(current), line: .waiting(due))
            }
            return Spot(big: .task(due), line: current.map { Line.now($0) } ?? .free(until: freeUntil))
        }
        let nextLine = next.map { Line.next($0) }
        if let current { return Spot(big: .on(current), line: nextLine) }
        if tasks.isEmpty { return Spot(big: .dayDone, line: nextLine) }
        return Spot(big: .free(until: freeUntil), line: nextLine)
    }

    /// The next ride you still have to leave for.
    static func nextRide(at now: Date, items: [Item]) -> Item? {
        items
            .filter { !$0.done && $0.kind == .ride && $0.leaveBy != nil && $0.start > now }
            .min { $0.start < $1.start }
    }

    // MARK: Slices

    /// Which of the six slices the day is in: before work, morning, lunch, afternoon, training, evening.
    /// 6 means every slice is full.
    static func slice(at now: Date, workStart: Date, lunch: Date, dinner: Date,
                      workout: (start: Date, end: Date)?, finished: Bool) -> Int {
        if finished { return 6 }
        let lunchOver = lunch.addingTimeInterval(45 * 60)
        let trainStart: Date
        let trainEnd: Date
        if let workout, workout.start > lunchOver {
            trainStart = workout.start.addingTimeInterval(-early)
            trainEnd = workout.end.addingTimeInterval(20 * 60)
        } else {
            // No workout, or one before lunch: split the afternoon in two instead.
            trainStart = lunchOver.addingTimeInterval(max(dinner.timeIntervalSince(lunchOver), 0) / 2)
            trainEnd = dinner.addingTimeInterval(-early)
        }
        let edges = [workStart, lunch.addingTimeInterval(-early), lunchOver, trainStart, trainEnd]
        return edges.filter { $0 <= now }.count
    }
}

extension OneThing {
    /// A timeline block as something Today can show. `title` and `detail` replace the block's own
    /// (the planned dish instead of "Lunch").
    static func item(from block: TimelineBlock, title: String? = nil, detail: String? = nil, done: Bool) -> Item {
        Item(id: block.id, title: title ?? block.title, detail: detail ?? block.subtitle,
             start: block.start, end: end(of: block), leaveBy: block.isDeparture ? (block.leaveBy ?? block.start) : nil,
             kind: kind(of: block), symbol: block.symbol, done: done)
    }

    static func end(of block: TimelineBlock) -> Date {
        if let end = block.end, end > block.start { return end }
        return block.start.addingTimeInterval(NowPlan.defaultLength)
    }

    static func kind(of block: TimelineBlock) -> Kind {
        // Your own events and calendar events are always events, whatever their title suggests.
        if block.eventID != nil || block.calendarTitle != nil { return .event }
        if mealSlot(of: block.id) != nil { return .meal }
        switch block.category {
        case .work: return .work
        case .commute: return .ride
        case .gym: return .workout
        case .sleep: return .quiet
        case .food, .general: return .event
        }
    }

    static func mealSlot(of blockID: String) -> MealSlot? {
        switch blockID {
        case "breakfast": return .breakfast
        case "lunch": return .lunch
        case "snack": return .snack
        case "dinner": return .dinner
        default: return nil
        }
    }
}
