import Foundation

// MARK: - Progress and records

/// One finished working set, detached from SwiftData so the math is easy to test.
struct LiftSet: Equatable {
    var exercise: String
    /// The workout's start time; sets with the same value belong to the same workout.
    var session: Date
    var weight: Double
    var reps: Int
}

/// Estimated one-rep max (Epley: weight × (1 + reps / 30)).
enum OneRepMax {
    static func estimate(weight: Double, reps: Int) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        if reps == 1 { return weight }
        return weight * (1 + Double(reps) / 30)
    }
}

/// One workout's numbers for one exercise.
struct LiftPoint: Identifiable, Equatable {
    var date: Date
    var topWeight: Double
    /// Reps done at the top weight (the most, if several sets were at it).
    var topReps: Int
    var best1RM: Double
    var volume: Double
    /// Most reps in one set (what matters for bodyweight moves).
    var maxReps: Int
    var sets: [LiftSet]
    var id: Date { date }
}

struct LiftRecords: Equatable {
    struct Record: Equatable {
        var value: Double
        var weight: Double
        var reps: Int
        var date: Date
    }
    var heaviest: Record?
    var best1RM: Record?
    var mostReps: Record?
    var bestVolume: Record?
}

/// One line in the "Your lifts" list.
struct LiftSummary: Identifiable, Equatable {
    var exercise: String
    var lastDate: Date
    var workouts: Int
    var latest: LiftPoint
    /// Change in estimated 1RM (or max reps for bodyweight) from the workout before; nil after one workout.
    var change: Double?
    var isBodyweight: Bool
    var id: String { exercise }
}

enum LiftProgress {
    /// Finished working sets (no warm-ups) from SwiftData.
    static func sets(from logs: [SetLog]) -> [LiftSet] {
        logs.filter { $0.isDone && !$0.isWarmup && $0.reps > 0 }
            .map { LiftSet(exercise: $0.exercise, session: $0.session?.date ?? $0.date, weight: $0.weight, reps: $0.reps) }
    }

    /// Per-workout numbers for one exercise, oldest first.
    static func points(for exercise: String, in sets: [LiftSet]) -> [LiftPoint] {
        let mine = sets.filter { $0.exercise == exercise }
        return Dictionary(grouping: mine, by: \.session).map { date, group in
            let top = group.map(\.weight).max() ?? 0
            let topReps = group.filter { $0.weight == top }.map(\.reps).max() ?? 0
            return LiftPoint(date: date, topWeight: top, topReps: topReps,
                             best1RM: group.map { OneRepMax.estimate(weight: $0.weight, reps: $0.reps) }.max() ?? 0,
                             volume: group.reduce(0) { $0 + $1.weight * Double($1.reps) },
                             maxReps: group.map(\.reps).max() ?? 0,
                             sets: group)
        }
        .sorted { $0.date < $1.date }
    }

    /// True when every set had no added weight (pull-ups, push-ups…).
    static func isBodyweight(_ points: [LiftPoint]) -> Bool {
        !points.isEmpty && points.allSatisfy { $0.topWeight <= 0 }
    }

    static func records(_ points: [LiftPoint]) -> LiftRecords {
        var r = LiftRecords()
        for p in points {
            for s in p.sets {
                if s.weight > (r.heaviest?.weight ?? -1) || (s.weight == r.heaviest?.weight && s.reps > (r.heaviest?.reps ?? 0)) {
                    r.heaviest = .init(value: s.weight, weight: s.weight, reps: s.reps, date: p.date)
                }
                let e = OneRepMax.estimate(weight: s.weight, reps: s.reps)
                if e > 0, e > (r.best1RM?.value ?? 0) {
                    r.best1RM = .init(value: e, weight: s.weight, reps: s.reps, date: p.date)
                }
                if Double(s.reps) > (r.mostReps?.value ?? 0) {
                    r.mostReps = .init(value: Double(s.reps), weight: s.weight, reps: s.reps, date: p.date)
                }
            }
            if p.volume > 0, p.volume > (r.bestVolume?.value ?? 0) {
                r.bestVolume = .init(value: p.volume, weight: p.topWeight, reps: p.topReps, date: p.date)
            }
        }
        return r
    }

    /// Every exercise you've logged, most recently trained first.
    static func summaries(_ sets: [LiftSet]) -> [LiftSummary] {
        Set(sets.map(\.exercise)).compactMap { name -> LiftSummary? in
            let points = points(for: name, in: sets)
            guard let latest = points.last else { return nil }
            let bodyweight = isBodyweight(points)
            let metric: (LiftPoint) -> Double = bodyweight ? { Double($0.maxReps) } : { $0.best1RM }
            let change = points.count >= 2 ? metric(latest) - metric(points[points.count - 2]) : nil
            return LiftSummary(exercise: name, lastDate: latest.date, workouts: points.count, latest: latest,
                               change: change, isBodyweight: bodyweight)
        }
        .sorted { $0.lastDate == $1.lastDate ? $0.exercise < $1.exercise : $0.lastDate > $1.lastDate }
    }

    /// "135 × 8, 135 × 8, 135 × 7" (or "12, 10, 9 reps" with no weight).
    static func describe(_ sets: [LiftSet]) -> String {
        if sets.allSatisfy({ $0.weight <= 0 }) {
            return sets.map { "\($0.reps)" }.joined(separator: ", ") + " reps"
        }
        return sets.map { "\(Coach.format($0.weight)) × \($0.reps)" }.joined(separator: ", ")
    }
}

// MARK: - Equipment, plates and warm-ups

/// How an exercise is loaded; changes the weight label, warm-ups and the plate math.
enum LoadKind: String, CaseIterable, Identifiable {
    case barbell, dumbbell, kettlebell, machine, bodyweight
    var id: String { rawValue }

    var title: String {
        switch self {
        case .barbell: return "Barbell"
        case .dumbbell: return "Dumbbells"
        case .kettlebell: return "Kettlebell"
        case .machine: return "Machine / cable"
        case .bodyweight: return "Bodyweight"
        }
    }

    var symbol: String {
        switch self {
        case .barbell: return "figure.strengthtraining.traditional"
        case .dumbbell: return "dumbbell.fill"
        case .kettlebell: return "scalemass.fill"
        case .machine: return "gearshape.fill"
        case .bodyweight: return "figure.core.training"
        }
    }

    /// Column header over the weight field.
    var weightLabel: String {
        switch self {
        case .barbell, .machine: return "LB"
        case .dumbbell: return "LB EACH"
        case .kettlebell: return "LB BELL"
        case .bodyweight: return "+LB"
        }
    }

    static let storeKey = "gym.loadKinds"

    /// A guess from the name, used until you pick one.
    static func guess(_ name: String) -> LoadKind {
        let n = name.lowercased()
        let kettlebell = ["kettlebell", "gorilla row", "turkish get", "suitcase deadlift", "single-leg deadlift", "farmer"]
        if kettlebell.contains(where: { n.contains($0) }) { return .kettlebell }
        let bodyweight = ["pull-up", "pull up", "pullup", "chin-up", "chin up", "chinup", "push-up", "push up", "pushup",
                          "dip", "plank", "sit-up", "sit up", "crunch", "burpee", "lunge walk", "air squat",
                          "hanging leg raise", "leg raise", "mountain climber", "inverted row",
                          "jump squat", "reverse lunge", "walking lunge", "glute bridge", "jumping jack", "dead bug", "bird dog",
                          "hollow hold", "superman", "wall sit"]
        if bodyweight.contains(where: { n.contains($0) }) && !n.contains("weighted") && !n.contains("machine")
            && !n.contains("cable") { return .bodyweight }
        if n.contains("dumbbell") || n.contains("db ") || n.hasPrefix("db") || n.contains("goblet")
            || n.contains("hammer curl") || n.contains("lateral raise") || n.contains("bicep curl") || n.contains("rear delt fly")
            || n.contains("overhead tricep") || n.contains("bulgarian") { return .dumbbell }
        if n.contains("cable") || n.contains("machine") || n.contains("pulldown") || n.contains("leg press")
            || n.contains("leg extension") || n.contains("leg curl") || n.contains("pushdown") || n.contains("pec deck")
            || n.contains("smith") || n.contains("seated row") || n.contains("face pull") || n.contains("fly") { return .machine }
        if n.contains("barbell") || n.contains("bench") || n.contains("squat") || n.contains("deadlift")
            || n.contains("skull crusher") || n.contains("preacher")
            || n.contains("overhead press") || n.contains("ohp") || n.contains("row") || n.contains("hip thrust") { return .barbell }
        return .machine
    }

    /// Your pick for an exercise, else the guess.
    static func of(_ exercise: String, defaults: UserDefaults = .standard) -> LoadKind {
        if let raw = saved(defaults)[exercise], let kind = LoadKind(rawValue: raw) { return kind }
        return guess(exercise)
    }

    static func set(_ kind: LoadKind, for exercise: String, defaults: UserDefaults = .standard) {
        var all = saved(defaults)
        all[exercise] = kind.rawValue
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: storeKey) }
    }

    private static func saved(_ defaults: UserDefaults) -> [String: String] {
        guard let data = defaults.data(forKey: storeKey),
              let all = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return all
    }
}

/// What to load on each side of the bar.
enum Plates {
    static let barKey = "pref.barWeight"
    static let standard: [Double] = [45, 35, 25, 10, 5, 2.5]

    static var barWeight: Double {
        let saved = UserDefaults.standard.double(forKey: barKey)
        return saved > 0 ? saved : 45
    }

    /// Plates per side, heaviest first, plus any weight that can't be made with these plates (total, both sides).
    /// Nil when the weight is no more than the bar.
    static func perSide(total: Double, bar: Double = 45, plates: [Double] = standard) -> (plates: [Double], leftover: Double)? {
        guard total > bar else { return nil }
        var side = (total - bar) / 2
        var result: [Double] = []
        for plate in plates.sorted(by: >) {
            while side >= plate - 0.001 {
                result.append(plate)
                side -= plate
            }
        }
        return (result, max(side, 0) * 2)
    }

    /// "45 + 25 + 5 a side".
    static func label(total: Double, bar: Double = 45) -> String? {
        guard let split = perSide(total: total, bar: bar), !split.plates.isEmpty else { return nil }
        var text = split.plates.map(Coach.format).joined(separator: " + ") + " a side"
        if split.leftover > 0.01 { text += " (\(Coach.format(split.leftover)) lb short)" }
        return text
    }
}

/// Warm-up sets building up to your first working weight.
enum Warmup {
    /// (weight, reps), lightest first. Empty when there's nothing to warm up to.
    static func plan(workWeight: Double, kind: LoadKind, bar: Double = 45) -> [(weight: Double, reps: Int)] {
        guard workWeight > 0, kind != .bodyweight else { return [] }
        let step: Double = workWeight < 50 ? 2.5 : 5
        func round(_ w: Double) -> Double { (w / step).rounded(.down) * step }
        var plan: [(Double, Int)] = []
        if kind == .barbell && workWeight >= bar + 40 { plan.append((bar, 10)) }
        for (pct, reps) in [(0.5, 8), (0.7, 5), (0.85, 3)] {
            var w = round(workWeight * pct)
            if kind == .barbell { w = max(w, bar) }
            let previous = plan.last?.0 ?? 0
            guard w > 0, workWeight > w, w > previous else { continue }
            plan.append((w, reps))
        }
        return plan.map { (weight: $0.0, reps: $0.1) }
    }
}

// MARK: - During a workout

/// What a workout adds up to: pounds if there was weight, otherwise reps.
struct WorkoutTotals: Equatable {
    var sets: Int
    var pounds: Double
    var reps: Int

    init(_ done: [SetLog]) {
        sets = done.count
        pounds = Coach.volume(done)
        reps = done.filter { !GymUnits.isTimed($0.exercise) }.reduce(0) { $0 + $1.reps }
    }

    var isWeight: Bool { pounds > 0 }
    /// "7,440 lb" or "84 reps".
    var label: String { isWeight ? "\(Int(pounds).formatted()) lb" : "\(reps.formatted()) reps" }
}

/// How a lift has been going, in a few words, with the numbers behind the little line.
struct LiftTrend: Equatable {
    var text: String
    /// Up to eight workouts, oldest first (estimated one-rep max, or reps for bodyweight).
    var values: [Double]

    static func make(_ points: [LiftPoint]) -> LiftTrend {
        let recent = Array(points.suffix(8))
        guard let first = recent.first, let last = recent.last else { return LiftTrend(text: "First time", values: []) }
        let body = LiftProgress.isBodyweight(recent)
        let values = recent.map { body ? Double($0.maxReps) : $0.best1RM }
        guard recent.count > 1 else { return LiftTrend(text: "Done once so far", values: values) }

        let days = last.date.timeIntervalSince(first.date) / 86400
        let weeks = max(Int((days / 7).rounded()), 1)
        let span = "in \(weeks) week\(weeks == 1 ? "" : "s")"
        let timed = GymUnits.isTimed(first.sets.first?.exercise ?? "")
        let unit = timed ? "sec" : "reps"
        if body {
            let change = last.maxReps - first.maxReps
            if change == 0 { return LiftTrend(text: "Steady at \(last.maxReps) \(unit)", values: values) }
            return LiftTrend(text: (change > 0 ? "Up " : "Down ") + "\(abs(change)) \(unit) " + span, values: values)
        }
        let change = last.topWeight - first.topWeight
        if change == 0 {
            let reps = last.topReps - first.topReps
            if reps > 0 { return LiftTrend(text: "Up \(reps) \(unit) at \(Coach.format(last.topWeight)) lb", values: values) }
            return LiftTrend(text: "Steady at \(Coach.format(last.topWeight)) lb", values: values)
        }
        return LiftTrend(text: (change > 0 ? "Up " : "Down ") + "\(Coach.format(abs(change))) lb " + span, values: values)
    }
}

enum WorkoutFlow {
    /// One exercise's sets in the order you do them: warm-ups, then working sets.
    static func sets(of exercise: String, in all: [SetLog]) -> [SetLog] {
        all.filter { $0.exercise == exercise }
            .sorted { ($0.isWarmup ? 0 : 1, $0.index) < ($1.isWarmup ? 0 : 1, $1.index) }
    }

    /// The set you're on: the next one of the exercise you picked, else the next in the workout.
    static func current(exercises: [String], sets all: [SetLog], picked: String?) -> SetLog? {
        if let picked, exercises.contains(picked),
           let next = sets(of: picked, in: all).first(where: { !$0.isDone }) { return next }
        for exercise in exercises {
            if let next = sets(of: exercise, in: all).first(where: { !$0.isDone }) { return next }
        }
        return nil
    }

    /// Index for a new working set (after the existing ones; warm-ups use negative indexes).
    static func nextIndex(_ sets: [SetLog]) -> Int {
        (sets.filter { !$0.isWarmup }.map(\.index).max() ?? -1) + 1
    }

    /// Exercises to suggest when adding one: yours first (most used), then common ones, filtered by what's typed.
    static func suggestions(query: String, yours: [String], exclude: [String], limit: Int = 30) -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var seen = Set(exclude.map { $0.lowercased() })
        var out: [String] = []
        for name in yours + library {
            let key = name.lowercased()
            guard !seen.contains(key), q.isEmpty || key.contains(q) else { continue }
            seen.insert(key)
            out.append(name)
            if out.count >= limit { break }
        }
        return out
    }

    /// Your exercise names, most-logged first.
    static func yours(_ logs: [SetLog], templates: [WorkoutTemplate]) -> [String] {
        var counts: [String: Int] = [:]
        for log in logs { counts[log.exercise, default: 0] += 1 }
        for t in templates { for e in t.exercises { counts[e, default: 0] += 0 } }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }

    static let library = [
        "Bench press", "Incline bench press", "Incline dumbbell press", "Dumbbell bench press", "Overhead press",
        "Dumbbell shoulder press", "Lateral raise", "Cable fly", "Pec deck", "Push-up", "Dip",
        "Tricep pushdown", "Overhead tricep extension", "Skull crusher",
        "Pull-up", "Chin-up", "Lat pulldown", "Seated cable row", "Barbell row", "One-arm dumbbell row",
        "Face pull", "Rear delt fly", "Bicep curl", "Hammer curl", "Preacher curl",
        "Squat", "Front squat", "Goblet squat", "Leg press", "Romanian deadlift", "Deadlift", "Hip thrust",
        "Bulgarian split squat", "Walking lunge", "Leg extension", "Leg curl", "Calf raise",
        "Plank", "Hanging leg raise", "Cable crunch",
        "Kettlebell swing", "Kettlebell clean", "Kettlebell press", "Kettlebell snatch", "Turkish get-up", "Kettlebell windmill",
        "Kettlebell halo", "Gorilla row", "Kettlebell front rack squat", "Suitcase deadlift", "Single-leg deadlift",
        "Kettlebell thruster", "Farmer's carry",
        "Air squat", "Jump squat", "Reverse lunge", "Glute bridge", "Burpee", "Mountain climber", "Jumping jack",
        "Inverted row", "Pike push-up", "Dead bug", "Bird dog", "Hollow hold", "Side plank", "Superman"
    ]
}
