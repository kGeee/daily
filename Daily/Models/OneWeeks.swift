import Foundation
import SwiftData

/// The rules behind the Week, Month, day and recap pages. No drawing here.
enum OneWeeks {
    /// Your calendar, with weeks starting on Monday.
    static func mondayFirst(_ base: Calendar = .current) -> Calendar {
        var cal = base
        cal.firstWeekday = 2
        return cal
    }

    // MARK: Which week

    static func title(offset: Int) -> String {
        if offset == 0 { return "This week" }
        if offset == 1 { return "Next week" }
        if offset == -1 { return "Last week" }
        return offset > 0 ? "In \(offset) weeks" : "\(-offset) weeks ago"
    }

    /// "Jan 11 to 17", or "Jan 25 to Feb 1" across two months.
    static func range(_ days: [Date], calendar cal: Calendar = .current) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        let start = first.formatted(.dateTime.month(.abbreviated).day())
        let sameMonth = cal.isDate(first, equalTo: last, toGranularity: .month)
        let end = sameMonth ? last.formatted(.dateTime.day()) : last.formatted(.dateTime.month(.abbreviated).day())
        return start + " to " + end
    }

    // MARK: Dinner

    enum Dinner: Equatable {
        case home(String)
        case out(String)
        /// Nothing planned or logged.
        case open

        var title: String? {
            switch self {
            case .home(let title), .out(let title): return title
            case .open: return nil
            }
        }

        /// The dish to draw. Meals out have no picture.
        var dish: String? {
            if case .home(let title) = self { return title }
            return nil
        }
    }

    /// What you had wins over what you planned.
    static func dinner(had: FoodEntry?, plan: MealPlan?) -> Dinner {
        if let had {
            if had.source == .out { return .out(had.name.isEmpty ? "Eating out" : had.name) }
            return .home(had.name.isEmpty ? "Dinner" : had.name)
        }
        guard let plan else { return .open }
        return plan.isEatingOut ? .out("Eating out") : .home(plan.title)
    }

    // MARK: Rides

    static let houseSymbol = "house.fill"

    /// One symbol for getting to work and one for getting back. Walks only count when there's nothing else.
    /// A house on a day with work and no ride.
    static func travel(_ items: [OneThing.Item]) -> [String] {
        let rides: [OneThing.Item] = items.filter { $0.kind == .ride }
        guard let work = items.first(where: { $0.kind == .work }) else {
            guard let first = ride(rides, last: false), let last = ride(rides, last: true) else { return [] }
            return first.id == last.id ? [first.symbol] : [first.symbol, last.symbol]
        }
        if rides.isEmpty { return [houseSymbol] }
        var symbols: [String] = []
        if let there = ride(rides.filter { $0.start < work.start }, last: false) { symbols.append(there.symbol) }
        if let back = ride(rides.filter { $0.start >= work.start }, last: true) { symbols.append(back.symbol) }
        return symbols
    }

    private static func ride(_ rides: [OneThing.Item], last: Bool) -> OneThing.Item? {
        let real = rides.filter { $0.symbol != StepKind.walk.symbol }
        let list = real.isEmpty ? rides : real
        return last ? list.last : list.first
    }

    // MARK: Week

    struct Row: Identifiable, Equatable {
        var date: Date
        var isToday: Bool
        var isPast: Bool
        /// Nil on a rest day.
        var workout: String?
        var travel: [String]
        var dinner: Dinner
        var id: Date { date }
    }

    /// "3 workouts, 6 dinners at home".
    static func line(_ rows: [Row]) -> String {
        let workouts = rows.filter { $0.workout != nil }.count
        let dinners = rows.filter { $0.dinner.dish != nil }.count
        var parts: [String] = []
        if workouts > 0 { parts.append(workouts == 1 ? "1 workout" : "\(workouts) workouts") }
        if dinners > 0 { parts.append(dinners == 1 ? "1 dinner at home" : "\(dinners) dinners at home") }
        if !parts.isEmpty { return parts.joined(separator: ", ") }
        return rows.allSatisfy(\.isPast) ? "Nothing saved that week" : "Nothing planned yet"
    }

    // MARK: A day ahead

    /// The quiet line under a row. `lifts` is how many exercises the workout has; `hasEnd` is false for an
    /// event without an end time.
    static func detail(for item: OneThing.Item, planned: Bool, protein: Int?, lifts: Int,
                       workoutEnd: Date?, hasEnd: Bool) -> String {
        switch item.kind {
        case .meal:
            guard planned else { return "Nothing planned yet" }
            let after = isAfterWorkout(item, workoutEnd: workoutEnd)
            if let protein { return after ? "\(protein) g, after your workout" : "\(protein) g protein" }
            if after { return "After your workout" }
            return OneThing.mealSlot(of: item.id)?.title ?? ""
        case .workout:
            let minutes = Int(item.end.timeIntervalSince(item.start) / 60)
            if lifts == 0 { return "\(minutes) min" }
            return (lifts == 1 ? "1 lift" : "\(lifts) lifts") + ", \(minutes) min"
        case .ride:
            return "Leave by " + time(item.leaveBy ?? item.start)
        case .work:
            return "Until " + time(item.end)
        case .event, .quiet:
            if !item.detail.isEmpty { return item.detail }
            return hasEnd ? "Until " + time(item.end) : ""
        }
    }

    /// The first two hours after training.
    private static func isAfterWorkout(_ item: OneThing.Item, workoutEnd: Date?) -> Bool {
        guard let workoutEnd else { return false }
        let gap = item.start.timeIntervalSince(workoutEnd)
        return gap >= 0 && gap <= 2 * 3600
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    // MARK: A day in the past

    struct Fact: Equatable {
        enum Kind: Equatable { case workout, food, dinner, steps }
        var kind: Kind
        var title: String
        var detail: String?
    }

    static func facts(workouts: [OneWorkout], protein: Int, calories: Int, dinner: Dinner,
                      dinnerLogged: Bool, steps: Int?) -> [Fact] {
        var facts: [Fact] = workouts.map { Fact(kind: .workout, title: $0.name, detail: $0.line) }
        let calorieText = "\(calories.formatted()) calories"
        if protein > 0 {
            facts.append(Fact(kind: .food, title: "\(protein) g of protein", detail: calories > 0 ? calorieText : nil))
        } else if calories > 0 {
            facts.append(Fact(kind: .food, title: calorieText, detail: nil))
        }
        switch dinner {
        case .home(let title):
            facts.append(Fact(kind: .dinner, title: title, detail: dinnerLogged ? "Dinner, cooked at home" : "Planned for dinner"))
        case .out(let title):
            facts.append(Fact(kind: .dinner, title: title, detail: dinnerLogged ? "Dinner out" : "Planned for dinner"))
        case .open:
            break
        }
        if let steps, steps > 0 {
            facts.append(Fact(kind: .steps, title: "\(steps.formatted()) steps", detail: nil))
        }
        return facts
    }
}

/// A finished workout as these pages show it.
struct OneWorkout: Equatable {
    var date: Date
    var name: String
    var sets: Int
    var minutes: Int

    init(date: Date, name: String, sets: Int, minutes: Int) {
        self.date = date
        self.name = name
        self.sets = sets
        self.minutes = minutes
    }

    /// Nil while the workout is still going.
    init?(_ session: WorkoutSession) {
        guard session.finishedAt != nil else { return nil }
        self.init(date: session.date, name: session.templateName,
                  sets: session.allSets.filter { $0.isDone && !$0.isWarmup }.count, minutes: session.activeMinutes)
    }

    /// "12 sets, 48 minutes".
    var line: String? {
        var parts: [String] = []
        if sets > 0 { parts.append(sets == 1 ? "1 set" : "\(sets) sets") }
        if minutes > 0 { parts.append(minutes == 1 ? "1 minute" : "\(minutes) minutes") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// The photo and the words kept for one day.
struct OneMoment {
    var photo: Data?
    var caption: String
    /// The check-in they came from, if any.
    var entry: JournalEntry?

    /// Your own photo first, then a photo of a meal. Pass one day's entries.
    static func of(entries: [JournalEntry], meals: [FoodEntry]) -> OneMoment {
        let newest: [JournalEntry] = entries.sorted { $0.date > $1.date }
        let words = newest.first { !$0.caption.isEmpty }?.caption ?? ""
        if let entry = newest.first(where: { $0.photo != nil }) {
            return OneMoment(photo: entry.photo, caption: entry.caption.isEmpty ? words : entry.caption, entry: entry)
        }
        let photos: [FoodEntry] = meals.filter { $0.photo != nil }.sorted { $0.date > $1.date }
        return OneMoment(photo: photos.first?.photo, caption: words, entry: newest.first)
    }
}

// MARK: - Month

/// Everything a month's grid shows, worked out once.
struct OneMonth {
    enum When: Equatable { case past, today, ahead }

    struct Day: Identifiable, Equatable {
        var date: Date
        var number: Int
        var when: When
        var photo: Data?
        var caption: String = ""
        var trained = false
        var sets = 0
        /// A workout is on the plan (today and later).
        var training = false
        var protein = 0
        var hitProtein = false
        var dinner: OneWeeks.Dinner = .open
        var id: Date { date }

        /// "Trained, 12 sets. 142 g protein."
        var summary: String {
            var parts: [String] = []
            if trained {
                parts.append(sets > 0 ? "Trained, " + (sets == 1 ? "1 set." : "\(sets) sets.") : "Trained.")
            } else if training {
                parts.append("Workout planned.")
            }
            if protein > 0 { parts.append("\(protein) g protein.") }
            if when != .past, let title = dinner.title { parts.append("Dinner: \(title).") }
            if !parts.isEmpty { return parts.joined(separator: " ") }
            if let title = dinner.title { return title + "." }
            if !caption.isEmpty || photo != nil { return "" }
            return when == .past ? "Nothing saved." : "Nothing planned yet."
        }

        var isEmpty: Bool { photo == nil && caption.isEmpty && !trained && protein == 0 && dinner == .open }
    }

    var start: Date
    /// Empty places before the 1st, with weeks starting on Monday.
    var blanks: Int
    var days: [Day]

    /// Today, else the last day with something on it, else the 1st.
    var firstSelection: Date {
        if let today = days.first(where: { $0.when == .today }) { return today.date }
        if days.last?.when == .past, let kept = days.last(where: { !$0.isEmpty }) { return kept.date }
        return days.first?.date ?? start
    }

    /// `training` holds the days with a workout planned, as starts of days.
    static func build(month: Date, now: Date, workouts: [OneWorkout], food: [FoodEntry], journal: [JournalEntry],
                      plans: [MealPlan], training: Set<Date>, proteinGoal: Int,
                      calendar base: Calendar = .current) -> OneMonth {
        let cal = OneWeeks.mondayFirst(base)
        let cells: [Date?] = MonthGrid.cells(for: month, calendar: cal)
        let dates: [Date] = cells.compactMap { $0 }
        let start = dates.first ?? cal.startOfDay(for: month)
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? start
        let today = cal.startOfDay(for: now)

        let monthFood = food.filter { $0.date >= start && $0.date < end }
        let foodByDay: [Date: [FoodEntry]] = Dictionary(grouping: monthFood) { cal.startOfDay(for: $0.date) }
        let monthJournal = journal.filter { $0.date >= start && $0.date < end }
        let journalByDay: [Date: [JournalEntry]] = Dictionary(grouping: monthJournal) { cal.startOfDay(for: $0.date) }
        let workoutsByDay: [Date: [OneWorkout]] = Dictionary(grouping: workouts) { cal.startOfDay(for: $0.date) }
        var dinnerPlans: [String: MealPlan] = [:]
        for plan in plans where plan.slot == .dinner { dinnerPlans[plan.dayKey] = plan }

        let days: [Day] = dates.map { date in
            let meals: [FoodEntry] = foodByDay[date] ?? []
            let done: [OneWorkout] = workoutsByDay[date] ?? []
            let moment = OneMoment.of(entries: journalByDay[date] ?? [], meals: meals)
            let protein: Int = meals.compactMap(\.protein).reduce(0, +)
            var day = Day(date: date, number: cal.component(.day, from: date),
                          when: date == today ? .today : (date < today ? .past : .ahead))
            day.photo = moment.photo
            day.caption = moment.caption
            day.trained = !done.isEmpty
            day.sets = done.reduce(0) { $0 + $1.sets }
            day.training = day.when != .past && training.contains(date)
            day.protein = protein
            day.hitProtein = proteinGoal > 0 && protein >= proteinGoal
            day.dinner = OneWeeks.dinner(had: meals.first { $0.slot == .dinner }, plan: dinnerPlans[DayKey.of(date)])
            return day
        }
        return OneMonth(start: start, blanks: cells.count - dates.count, days: days)
    }

    /// The days with a workout planned that you haven't called off. Reads each kind of day's routine once.
    static func trainingDays(in days: [Date], planner: DayPlanner) -> Set<Date> {
        var known: [String: [String]] = [:]
        var result = Set<Date>()
        for day in days {
            guard let type = planner.type(for: day) else { continue }
            let gym: [String] = known[type.rawValue] ?? Routines.steps(for: type).filter { $0.kind == .gym }.map(\.id)
            known[type.rawValue] = gym
            guard !gym.isEmpty else { continue }
            let changes = Routines.overrides(for: DayKey.of(day))
            if gym.contains(where: { changes[$0]?.skipped != true }) { result.insert(day) }
        }
        return result
    }

    /// The month to look back on: the one you're viewing once it's over, else the last one that is.
    static func recapMonth(viewing: Date, now: Date, calendar cal: Calendar = .current) -> Date {
        let current = cal.dateInterval(of: .month, for: now)?.start ?? now
        let viewed = cal.dateInterval(of: .month, for: viewing)?.start ?? viewing
        if viewed < current { return viewed }
        return cal.date(byAdding: .month, value: -1, to: current) ?? current
    }
}

// MARK: - Recap

/// A month in numbers.
struct OneRecap: Equatable {
    struct Lift: Equatable {
        var exercise: String
        /// Pounds more than before the month.
        var gain: Double
    }

    struct Dish: Identifiable, Equatable {
        var name: String
        var times: Int
        var id: String { name }
    }

    var month: Date
    /// The month isn't over yet.
    var isCurrent: Bool
    var trained: Int
    var trainedBefore: Int
    /// Average on the days you logged some.
    var protein: Int?
    var homeDinners: Int
    var lift: Lift?
    var dishes: [Dish]

    var name: String { month.formatted(.dateTime.month(.wide)) }
    var isEmpty: Bool { trained == 0 && protein == nil && homeDinners == 0 && lift == nil && dishes.isEmpty }

    var trainedText: String { trained == 1 ? "Once" : "\(trained) times" }

    /// "Two more than November."
    func comparison(calendar cal: Calendar = .current) -> String? {
        if isCurrent { return "So far this month." }
        guard trainedBefore > 0, let previous = cal.date(byAdding: .month, value: -1, to: month) else { return nil }
        let before = previous.formatted(.dateTime.month(.wide))
        let difference = trained - trainedBefore
        if difference == 0 { return "The same as \(before)." }
        return Self.word(abs(difference)) + (difference > 0 ? " more than " : " fewer than ") + before + "."
    }

    static func word(_ n: Int) -> String {
        let words = ["None", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]
        return words.indices.contains(n) ? words[n] : "\(n)"
    }

    /// "7 h 5 min".
    static func sleepText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60) h \(minutes % 60) min"
    }

    /// The numbers as lines, for sharing.
    var lines: [String] {
        var lines: [String] = []
        if trained > 0 { lines.append(trained == 1 ? "Trained once" : "Trained \(trained) times") }
        if let protein { lines.append("\(protein) g of protein a day") }
        if homeDinners > 0 { lines.append(homeDinners == 1 ? "1 dinner at home" : "\(homeDinners) dinners at home") }
        if let lift { lines.append("+\(Coach.format(lift.gain)) lb on \(lift.exercise.lowercased())") }
        if !dishes.isEmpty { lines.append("Ate the most: " + dishes.map(\.name).joined(separator: ", ")) }
        return lines
    }

    var text: String { (["My \(name)"] + lines).joined(separator: "\n") }

    static func make(month: Date, now: Date, workouts: [Date], food: [FoodEntry], sets: [LiftSet],
                     calendar cal: Calendar = .current) -> OneRecap {
        let start = cal.dateInterval(of: .month, for: month)?.start ?? month
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? start
        let before = cal.date(byAdding: .month, value: -1, to: start) ?? start
        let meals = food.filter { $0.date >= start && $0.date < end }

        var proteinByDay: [Date: Int] = [:]
        for meal in meals {
            if let protein = meal.protein, protein > 0 {
                proteinByDay[cal.startOfDay(for: meal.date), default: 0] += protein
            }
        }
        var average: Int?
        if !proteinByDay.isEmpty {
            let total: Int = proteinByDay.values.reduce(0, +)
            average = Int((Double(total) / Double(proteinByDay.count)).rounded())
        }
        let dinners = meals.filter { $0.slot == .dinner && $0.source.isHome }
        let dinnerDays = Set(dinners.map { cal.startOfDay(for: $0.date) })

        return OneRecap(month: start, isCurrent: now >= start && now < end,
                        trained: workouts.filter { $0 >= start && $0 < end }.count,
                        trainedBefore: workouts.filter { $0 >= before && $0 < start }.count,
                        protein: average, homeDinners: dinnerDays.count,
                        lift: topLift(sets, from: start, to: end), dishes: topDishes(meals))
    }

    /// The lift whose heaviest weight went up most, compared with the last workout before the month
    /// (or the first one in it). Bodyweight moves have no weight to compare.
    static func topLift(_ sets: [LiftSet], from start: Date, to end: Date) -> Lift? {
        let names = Set(sets.filter { $0.session >= start && $0.session < end }.map(\.exercise))
        var best: Lift?
        for name in names.sorted() {
            let points = LiftProgress.points(for: name, in: sets)
            let inside = points.filter { $0.date >= start && $0.date < end }
            guard let top = inside.map(\.topWeight).max(),
                  let base = points.last(where: { $0.date < start }) ?? inside.first,
                  base.topWeight > 0 else { continue }
            let gain = top - base.topWeight
            if gain > (best?.gain ?? 0) { best = Lift(exercise: name, gain: gain) }
        }
        return best
    }

    /// The three dishes you had most, leftovers included. Something you had once isn't a habit.
    static func topDishes(_ meals: [FoodEntry]) -> [Dish] {
        var counts: [String: Dish] = [:]
        for meal in meals {
            let name = Leftovers.dish(from: meal.name).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            counts[key, default: Dish(name: name, times: 0)].times += 1
        }
        let sorted = counts.values.filter { $0.times > 1 }.sorted { a, b in
            a.times == b.times ? a.name < b.name : a.times > b.times
        }
        return Array(sorted.prefix(3))
    }
}
