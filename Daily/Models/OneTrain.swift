import Foundation

/// The rules and sentences behind the Train pages, kept out of the views so they can be tested.
enum OneTrain {
    // MARK: Words

    /// "Bench press" inside a sentence is "bench press". Names with other capitals ("DB row") stay as they are.
    static func inSentence(_ name: String) -> String {
        guard let first = name.first else { return name }
        let rest = String(name.dropFirst())
        guard !rest.contains(where: { $0.isUppercase }) else { return name }
        return first.lowercased() + rest
    }

    /// The form guides are written with straight apostrophes.
    static func curly(_ text: String) -> String { text.replacingOccurrences(of: "'", with: "’") }

    /// "160 × 8", or "12 reps" and "30 sec" with no weight.
    static func amount(weight: Double, reps: Int, exercise: String) -> String {
        weight > 0 ? "\(Coach.format(weight)) × \(reps)" : GymUnits.count(reps, exercise)
    }

    /// The coach's reason as a line under a lift: "Up 5 lb, you hit all 10s".
    static func why(_ target: Coach.Target) -> String {
        target.reason.hasPrefix("+") ? "Up " + String(target.reason.dropFirst()) : target.reason
    }

    /// One workout's sets of a lift: "160 × 8, 8, 8" while the weight stays the same.
    static func setsLine(_ sets: [LiftSet]) -> String {
        guard let first = sets.first else { return "" }
        let counts = sets.map { String($0.reps) }.joined(separator: ", ")
        let isTimed = GymUnits.isTimed(first.exercise)
        guard sets.allSatisfy({ $0.weight == first.weight }) else { return LiftProgress.describe(sets) }
        if first.weight <= 0 { return counts + (isTimed ? " sec" : " reps") }
        return Coach.format(first.weight) + " × " + counts + (isTimed ? " sec" : "")
    }

    /// "44 minutes", "1 hour 12 min".
    static func length(minutes: Int) -> String {
        if minutes < 1 { return "Under a minute" }
        if minutes == 1 { return "1 minute" }
        if minutes < 60 { return "\(minutes) minutes" }
        let hours = minutes / 60, left = minutes % 60
        let start = hours == 1 ? "1 hour" : "\(hours) hours"
        return left == 0 ? start : start + " \(left) min"
    }

    /// "45 sec", "2 min", "1 min 30 sec".
    static func restLength(_ seconds: Int) -> String {
        let minutes = seconds / 60, left = seconds % 60
        if minutes == 0 { return "\(left) sec" }
        return left == 0 ? "\(minutes) min" : "\(minutes) min \(left) sec"
    }

    static func sets(_ count: Int) -> String { count == 1 ? "1 set" : "\(count) sets" }

    // MARK: Before a workout

    /// What to do first, from the sets the workout will start with.
    static func firstLift(_ exercise: String, plan: [(weight: Double, reps: Int)], isNew: Bool, kind: LoadKind,
                          bar: Double = 45) -> String {
        guard let first = plan.first else { return "" }
        let name = inSentence(exercise)
        let isTimed = GymUnits.isTimed(exercise)
        let count = isTimed ? "\(first.reps) seconds" : GymUnits.count(first.reps, exercise)
        let much = plan.count == 1 ? count : count + ", \(plan.count) times"
        if first.weight <= 0 {
            if isNew, !isTimed, kind != .bodyweight {
                return "Start with \(name). Pick a weight you can do \(first.reps) times."
            }
            return "Start with \(name), \(much)."
        }
        if isNew, kind == .barbell, first.weight == bar {
            return "Start with \(name) and just the bar, \(much)."
        }
        let weight = Coach.format(first.weight) + (kind == .dumbbell ? " lb each" : " lb")
        let lift = name + " at " + weight + " for " + much + "."
        if kind == .barbell, first.weight >= bar + 40 { return "Warm up with the empty bar, then " + lift }
        return "Start with " + lift
    }

    /// The first day after today that `trains` says yes to, up to two weeks out.
    static func nextDay(after now: Date, calendar: Calendar = .current, trains: (Date) -> Bool) -> Date? {
        let today = calendar.startOfDay(for: now)
        for ahead in 1...14 {
            guard let day = calendar.date(byAdding: .day, value: ahead, to: today) else { continue }
            if trains(day) { return day }
        }
        return nil
    }

    /// "tomorrow", "on Thursday", or "on Thursday, January 14" when it's a week or more away.
    static func dayName(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
        let from = calendar.startOfDay(for: now), to = calendar.startOfDay(for: day)
        let ahead = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        if ahead == 1 { return "tomorrow" }
        if ahead < 7 { return "on " + day.formatted(.dateTime.weekday(.wide)) }
        return "on " + day.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    /// The meal to point at: the latest one that's due, else the next one coming up.
    static func nextMeal(at now: Date, items: [OneThing.Item]) -> OneThing.Item? {
        let open = items.filter { $0.kind == .meal && !$0.done && OneThing.lapses($0) > now }
        let due = open.filter { $0.start.addingTimeInterval(-OneThing.early) <= now }.max { $0.start < $1.start }
        return due ?? open.min { $0.start < $1.start }
    }

    // MARK: Progress

    /// How far a lift has come over the last six months.
    struct Rise: Equatable {
        var exercise: String
        /// In `unit`; below zero when it went down.
        var change: Double
        /// "lb", "reps" or "sec".
        var unit: String
        /// One per workout, oldest first.
        var points: [LiftPoint]

        var latest: Double { points.last.map { value($0) } ?? 0 }
        func value(_ point: LiftPoint) -> Double { unit == "lb" ? point.topWeight : Double(point.maxReps) }
    }

    static let window: TimeInterval = 183 * 86_400

    /// Nil until a lift has been done in two workouts.
    static func rise(_ exercise: String, in sets: [LiftSet], now: Date) -> Rise? {
        let from = now.addingTimeInterval(-window)
        let points = LiftProgress.points(for: exercise, in: sets).filter { $0.date >= from }
        guard points.count > 1 else { return nil }
        let unit = LiftProgress.isBodyweight(points) ? (GymUnits.isTimed(exercise) ? "sec" : "reps") : "lb"
        var rise = Rise(exercise: exercise, change: 0, unit: unit, points: points)
        rise.change = rise.latest - rise.value(points[0])
        return rise
    }

    /// The lift whose weight went up most, once it has at least three workouts behind it.
    static func bestRise(in sets: [LiftSet], now: Date) -> Rise? {
        let names = Set(sets.map(\.exercise)).sorted()
        let rises = names.compactMap { rise($0, in: sets, now: now) }
            .filter { $0.unit == "lb" && $0.change > 0 && $0.points.count >= 3 }
        return rises.max { $0.change < $1.change }
    }

    /// "since November", or "since November 4" when that's this month.
    static func since(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, equalTo: now, toGranularity: .month) {
            return "since " + date.formatted(.dateTime.month(.wide).day())
        }
        return "since " + date.formatted(.dateTime.month(.wide))
    }

    /// "20 lb", "1 rep".
    static func size(_ change: Double, unit: String) -> String {
        let number = Coach.format(abs(change))
        return unit == "reps" && number == "1" ? "1 rep" : number + " " + unit
    }

    /// "Up 20 lb since November", "Steady at 155 lb".
    static func headline(_ rise: Rise, now: Date) -> String {
        guard rise.change != 0, let first = rise.points.first else {
            return "Steady at " + size(rise.latest, unit: rise.unit)
        }
        return (rise.change > 0 ? "Up " : "Down ") + size(rise.change, unit: rise.unit) + " " + since(first.date, now: now)
    }

    /// "Bench press is up 20 lb since November".
    static func title(_ rise: Rise, now: Date) -> String {
        let text = headline(rise, now: now)
        return rise.exercise + " is " + text.prefix(1).lowercased() + String(text.dropFirst())
    }

    // MARK: After a workout

    struct Gain: Equatable {
        var exercise: String
        var pounds: Double
    }

    /// What went up since the last time you did it, biggest jump first.
    static func gains(done: [LiftSet], earlier: [LiftSet]) -> [Gain] {
        let names = Set(done.map(\.exercise)).sorted()
        let gains: [Gain] = names.compactMap { name -> Gain? in
            let top = done.filter { $0.exercise == name }.map(\.weight).max() ?? 0
            let before = LiftProgress.points(for: name, in: earlier).last?.topWeight ?? 0
            guard before > 0, top > before else { return nil }
            return Gain(exercise: name, pounds: top - before)
        }
        return gains.sorted { $0.pounds == $1.pounds ? $0.exercise < $1.exercise : $0.pounds > $1.pounds }
    }

    /// True when every set reached what the coach asked for, and none was left undone.
    static func hitEveryRep(done: [LiftSet], targets: [String: Coach.Target], unfinished: Int) -> Bool {
        guard unfinished == 0, !targets.isEmpty else { return false }
        return targets.allSatisfy { name, target in
            let mine = done.filter { $0.exercise == name }
            return !mine.isEmpty && mine.allSatisfy { $0.weight >= target.weight && $0.reps >= target.reps }
        }
    }

    /// "12 sets. Bench press went up 5 lb, and you hit every rep."
    static func doneLine(setCount: Int, gains: [Gain], hitEveryRep: Bool, cardio: String?) -> String {
        var parts: [String] = []
        if setCount > 0 { parts.append(sets(setCount) + ".") }
        if let first = gains.first {
            var line = "\(first.exercise) went up \(Coach.format(first.pounds)) lb"
            if hitEveryRep {
                line += ", and you hit every rep"
            } else if gains.count > 1 {
                line += " and \(inSentence(gains[1].exercise)) \(Coach.format(gains[1].pounds)) lb"
            }
            parts.append(line + ".")
        } else if hitEveryRep {
            parts.append("You hit every rep.")
        }
        if let cardio { parts.append(cardio + ".") }
        return parts.isEmpty ? "No sets logged this time." : parts.joined(separator: " ")
    }

    /// "20 min incline walk", or nil with no cardio.
    static func cardio(minutes: Int, kindRaw: String) -> String? {
        guard minutes > 0 else { return nil }
        guard let kind = CardioKind(rawValue: kindRaw), kind != .other else { return "\(minutes) min of cardio" }
        return "\(minutes) min " + kind.title.lowercased()
    }

    /// The wedge of the day the workout was in (see `OneThing.slice`).
    static func slice(start: Date, end: Date, workStart: Date, lunch: Date, dinner: Date) -> Int {
        let index = OneThing.slice(at: start, workStart: workStart, lunch: lunch, dinner: dinner,
                                   workout: (start: start, end: end), finished: false)
        return min(index, 5)
    }

    /// The finished workout as plain text, for sharing.
    static func shareText(name: String, minutes: Int, lifts: [(name: String, sets: String)], cardio: String?) -> String {
        var lines = [name + ", " + inSentence(length(minutes: minutes))]
        lines += lifts.map { $0.name + ": " + $0.sets }
        if let cardio { lines.append(cardio) }
        return lines.joined(separator: "\n")
    }
}
