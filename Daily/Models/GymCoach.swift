import Foundation

/// Simple progressive-overload rules for what to lift next time.
enum Coach {
    struct Target: Equatable {
        var weight: Double
        var reps: Int
        var reason: String
    }

    static let repRange = 8...10

    static func increment(for weight: Double) -> Double {
        weight < 50 ? 2.5 : 5
    }

    /// Common kettlebells in pounds (4 to 48 kg). The next one up is a big jump, so you earn it with more reps.
    static let bells: [Double] = [9, 13, 18, 26, 35, 44, 53, 62, 70, 80, 88, 97, 106]
    static let bellReps = 8...12

    /// Based on the finished sets from last time.
    static func target(lastSets: [SetLog]) -> Target? {
        let done = lastSets.filter { $0.isDone && !$0.isWarmup }
        guard let top = done.map(\.weight).max() else { return nil }
        let atTop = done.filter { $0.weight == top }
        let minReps = atTop.map(\.reps).min() ?? 0

        let exercise = atTop.first?.exercise ?? ""

        if GymUnits.isTimed(exercise) {
            return Target(weight: top, reps: minReps + 5, reason: "5 more seconds than last time")
        }
        if LoadKind.of(exercise) == .kettlebell, top > 0 {
            if minReps >= bellReps.upperBound, let next = bells.first(where: { $0 > top }) {
                return Target(weight: next, reps: bellReps.lowerBound, reason: "Next bell up, you hit all \(minReps)s")
            }
            return Target(weight: top, reps: minReps + 1, reason: "Same bell, one more rep")
        }
        if top <= 0 {
            return Target(weight: 0, reps: minReps + 1, reason: "One more rep than last time")
        }
        if minReps >= repRange.upperBound {
            let next = top + increment(for: top)
            return Target(weight: next, reps: repRange.lowerBound,
                          reason: "+\(format(next - top)) lb, you hit all \(minReps)s")
        }
        if minReps >= repRange.lowerBound {
            return Target(weight: top, reps: min(minReps + 1, repRange.upperBound),
                          reason: "Same weight, aim for \(min(minReps + 1, repRange.upperBound))s")
        }
        return Target(weight: top, reps: repRange.lowerBound, reason: "Stay at \(format(top)) until you get \(repRange.lowerBound)s")
    }

    /// The sets to do for one exercise: the target if there is one, last time's sets, or a first try.
    static func plan(for exercise: String, last: [SetLog]) -> [(weight: Double, reps: Int)] {
        if let target = Self.target(lastSets: last) {
            return Array(repeating: (weight: target.weight, reps: target.reps), count: max(last.count, 3))
        }
        if !last.isEmpty { return last.map { (weight: $0.weight, reps: $0.reps) } }
        let start: Double = LoadKind.of(exercise) == .barbell ? Plates.barWeight : 0
        let reps = GymUnits.isTimed(exercise) ? 30 : 10
        return Array(repeating: (weight: start, reps: reps), count: 3)
    }

    static func format(_ weight: Double) -> String {
        weight == weight.rounded() ? String(Int(weight)) : String(format: "%.1f", weight)
    }

    /// Total weight moved (weight × reps of finished sets).
    static func volume(_ sets: [SetLog]) -> Double {
        sets.filter { $0.isDone && !$0.isWarmup }.reduce(0) { $0 + $1.weight * Double($1.reps) }
    }

    /// Exercises where this session's heaviest finished set beats every earlier session.
    static func newBests(in session: WorkoutSession, allSets: [SetLog]) -> [(exercise: String, weight: Double, reps: Int)] {
        var result: [(String, Double, Int)] = []
        let mine = session.allSets.filter { $0.isDone && !$0.isWarmup }
        for exercise in Set(mine.map(\.exercise)).sorted() {
            guard let best = mine.filter({ $0.exercise == exercise }).max(by: { $0.weight < $1.weight }), best.weight > 0
            else { continue }
            let earlier = allSets.filter {
                $0.exercise == exercise && $0.isDone && !$0.isWarmup && $0.session?.persistentModelID != session.persistentModelID
                    && ($0.session?.date ?? .distantFuture) < session.date
            }
            guard !earlier.isEmpty else { continue }
            if best.weight > (earlier.map(\.weight).max() ?? 0) {
                result.append((exercise, best.weight, best.reps))
            }
        }
        return result.map { (exercise: $0.0, weight: $0.1, reps: $0.2) }
    }

    /// What the AI coach gets to see: your splits, recent workouts and body weight.
    static func context(templates: [WorkoutTemplate], sessions: [WorkoutSession], weightLb: Double?, now: Date) -> String {
        var lines: [String] = []
        if let weightLb { lines.append("Body weight: \(Int(weightLb)) lb") }
        let splits = templates.sorted { $0.order < $1.order }.map { t in
            t.isCardio ? "\(t.name) (cardio)" : "\(t.name): " + t.exercises.joined(separator: ", ")
        }
        if !splits.isEmpty { lines.append("Their workout splits: " + splits.joined(separator: " | ")) }
        let recent = sessions.filter { $0.finishedAt != nil }.sorted { $0.date > $1.date }.prefix(8)
        if !recent.isEmpty {
            lines.append("Recent workouts (newest first):")
            for s in recent {
                let days = Calendar.current.dateComponents([.day], from: s.date, to: now).day ?? 0
                var parts: [String] = []
                for exercise in s.exercises {
                    let sets = s.allSets.filter { $0.exercise == exercise && $0.isDone && !$0.isWarmup }.sorted { $0.index < $1.index }
                    guard !sets.isEmpty else { continue }
                    parts.append(exercise + " " + sets.map { "\(format($0.weight))×\($0.reps)" }.joined(separator: ", "))
                }
                if s.cardioMinutes > 0 { parts.append("cardio \(s.cardioMinutes) min") }
                lines.append("- \(days == 0 ? "today" : "\(days)d ago") \(s.templateName): " + parts.joined(separator: "; "))
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// This week at the gym.
struct GymWeek {
    var workouts: Int
    var calories: Int
    var volume: Double
    /// Calories per day, Monday first (or the calendar's first weekday).
    var daily: [(day: Date, calories: Int)]

    static func make(sessions: [WorkoutSession], now: Date) -> GymWeek {
        let cal = Calendar.current
        guard let week = cal.dateInterval(of: .weekOfYear, for: now) else {
            return GymWeek(workouts: 0, calories: 0, volume: 0, daily: [])
        }
        let inWeek = sessions.filter { $0.finishedAt != nil && week.contains($0.date) }
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: week.start) }
        let daily = days.map { day in
            (day: day, calories: inWeek.filter { cal.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + Burn.calories(for: $1) })
        }
        return GymWeek(workouts: inWeek.count,
                       calories: inWeek.reduce(0) { $0 + Burn.calories(for: $1) },
                       volume: inWeek.reduce(0) { $0 + Coach.volume($1.allSets) },
                       daily: daily)
    }
}
