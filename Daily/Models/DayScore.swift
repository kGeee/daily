import Foundation

/// The three parts of the day score on Today.
enum ScoreRing: String, CaseIterable, Identifiable {
    case body, fuel, plan
    var id: String { rawValue }

    var title: String {
        switch self {
        case .body: return "Body"
        case .fuel: return "Fuel"
        case .plan: return "Plan"
        }
    }
}

/// One point toward the day score. It counts when it's done; `progress` shows how close a partly done one is.
struct ScoreItem: Identifiable, Equatable {
    var ring: ScoreRing
    var title: String
    /// 0…1
    var progress: Double
    var id: String { ring.rawValue + title }
    var isDone: Bool { progress >= 0.999 }
}

/// Everything a day's score is worked out from.
struct ScoreInputs: Equatable {
    var waterOz = 0
    var waterGoal = 100
    var workoutDone = false
    var gymPlanned = false
    /// How many of breakfast, lunch and dinner have something logged.
    var mainMealsLogged = 0
    /// Which of them (when known); otherwise the first `mainMealsLogged` count as done.
    var mainMeals: Set<MealSlot> = []
    var protein = 0
    var proteinGoal = 140
    var timelineDone = 0
    var timelineTotal = 0
    var checkedIn = false
    var checkInExpected = false
    /// From Apple Health, when it's turned on (nil = not counted).
    var steps: Int? = nil
    var stepGoal = 8000
}

/// The day score: one point per thing below, so the number always adds up
/// (e.g. 4/10 = Body 0/2 + Fuel 1/3 + Plan 3/5).
struct DayScore: Equatable {
    var items: [ScoreItem]

    init(_ inputs: ScoreInputs) {
        var items: [ScoreItem] = []
        func fraction(_ value: Int, _ goal: Int) -> Double { goal > 0 ? min(Double(value) / Double(goal), 1) : 1 }

        // Body
        if let steps = inputs.steps {
            items.append(ScoreItem(ring: .body, title: "Walk \(inputs.stepGoal.formatted()) steps",
                                   progress: fraction(steps, inputs.stepGoal)))
        }
        if inputs.gymPlanned || inputs.workoutDone {
            items.append(ScoreItem(ring: .body, title: "Finish a workout", progress: inputs.workoutDone ? 1 : 0))
        }

        // Fuel
        let slots: [MealSlot] = [.breakfast, .lunch, .dinner]
        for (index, slot) in slots.enumerated() {
            let done = inputs.mainMeals.isEmpty ? index < inputs.mainMealsLogged : inputs.mainMeals.contains(slot)
            items.append(ScoreItem(ring: .fuel, title: "Log " + slot.title.lowercased(), progress: done ? 1 : 0))
        }
        items.append(ScoreItem(ring: .fuel, title: "Reach \(inputs.proteinGoal)g protein",
                               progress: fraction(inputs.protein, inputs.proteinGoal)))
        items.append(ScoreItem(ring: .fuel, title: "Drink \(inputs.waterGoal) oz of water",
                               progress: fraction(inputs.waterOz, inputs.waterGoal)))

        // Plan
        if inputs.timelineTotal > 0 {
            let half = max(1, (inputs.timelineTotal + 1) / 2)
            items.append(ScoreItem(ring: .plan, title: "Check off half your timeline",
                                   progress: fraction(inputs.timelineDone, half)))
            if inputs.timelineTotal > 1 {
                items.append(ScoreItem(ring: .plan, title: "Check off your whole timeline",
                                       progress: fraction(inputs.timelineDone, inputs.timelineTotal)))
            }
        }
        if inputs.checkInExpected || inputs.checkedIn {
            items.append(ScoreItem(ring: .plan, title: "Midday check-in", progress: inputs.checkedIn ? 1 : 0))
        }
        self.items = items
    }

    func items(in ring: ScoreRing) -> [ScoreItem] { items.filter { $0.ring == ring } }

    /// Points earned (things done).
    var points: Int { items.filter(\.isDone).count }
    /// Points available today.
    var total: Int { items.count }

    func points(in ring: ScoreRing) -> Int { items(in: ring).filter(\.isDone).count }

    /// 0…1 done for one part (a part with nothing in it counts as full).
    func value(_ ring: ScoreRing) -> Double {
        let list = items(in: ring)
        guard !list.isEmpty else { return 1 }
        return Double(points(in: ring)) / Double(list.count)
    }

    /// 0…100: share of today's points, for comparing days.
    var score: Int {
        guard total > 0 else { return 100 }
        return Int((Double(points) / Double(total) * 100).rounded())
    }

    /// "4/10"
    var label: String { "\(points)/\(total)" }

    var isClosed: Bool { total > 0 && points == total }

    /// The most useful next thing to do: in the part that's furthest behind, the thing that's closest to done.
    var hint: String? {
        guard let ring = ScoreRing.allCases.filter({ value($0) < 0.999 }).min(by: { value($0) < value($1) }),
              let item = items(in: ring).filter({ !$0.isDone }).max(by: { $0.progress < $1.progress }) else { return nil }
        return item.title + " · +1 " + ring.title
    }
}

/// Streaks that forgive a missed day now and then.
enum Streaks {
    struct Result: Equatable {
        var current: Int
        var best: Int
        var freezes: Int
        /// Days a freeze covered (so the calendar can show them).
        var frozen: Set<Date>
    }

    static let maxFreezes = 2

    /// Daily streak over `active` days (start-of-day dates). You earn a freeze each week (Mon–Sun, or the
    /// calendar's week) with at least `weeklyTarget` active days; a missed day spends one instead of breaking
    /// the streak. Today not being done yet never breaks it.
    static func daily(active: Set<Date>, today: Date, since start: Date, weeklyTarget: Int = 5,
                      calendar cal: Calendar = .current) -> Result {
        let todayStart = cal.startOfDay(for: today)
        var day = cal.startOfDay(for: start)
        var current = 0, best = 0, freezes = 0
        var frozen = Set<Date>()
        var weekActive = 0

        while day <= todayStart {
            let isActive = active.contains(day)
            if isActive {
                current += 1
                weekActive += 1
            } else if day == todayStart {
                // Still time today.
            } else if current > 0 && freezes > 0 {
                freezes -= 1
                frozen.insert(day)
            } else {
                current = 0
            }
            best = max(best, current)

            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            if cal.component(.weekday, from: next) == cal.firstWeekday {
                if weekActive >= weeklyTarget { freezes = min(freezes + 1, maxFreezes) }
                weekActive = 0
            }
            day = next
        }
        return Result(current: current, best: best, freezes: freezes, frozen: frozen)
    }

    /// Weeks in a row with at least `perWeek` workouts (this week counts once it's reached, and doesn't break it before).
    static func weekly(dates: [Date], perWeek: Int, today: Date, calendar cal: Calendar = .current) -> (current: Int, best: Int) {
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: today) else { return (0, 0) }
        var counts: [Date: Int] = [:]
        for d in dates {
            if let w = cal.dateInterval(of: .weekOfYear, for: d)?.start { counts[w, default: 0] += 1 }
        }
        guard let earliest = counts.keys.min() else { return (0, 0) }
        var week = earliest
        var current = 0, best = 0
        while week <= thisWeek.start {
            let hit = (counts[week] ?? 0) >= perWeek
            if hit {
                current += 1
            } else if week != thisWeek.start {
                current = 0
            }
            best = max(best, current)
            guard let next = cal.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }
        return (current, best)
    }
}

/// Goals you can pick at the end of the Sunday recap.
enum WeekGoal: String, CaseIterable, Identifiable {
    case eatOutLess, moreWorkouts, water, closeDays
    var id: String { rawValue }
    static let key = "pref.weekGoal"

    var symbol: String {
        switch self {
        case .eatOutLess: return "house.fill"
        case .moreWorkouts: return "dumbbell.fill"
        case .water: return "drop.fill"
        case .closeDays: return "circle.circle.fill"
        }
    }
}
