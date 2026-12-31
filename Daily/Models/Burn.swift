import Foundation

/// Kinds of cardio. The treadmill ones are worked out from speed and incline (`Treadmill`); the rest use a
/// rough MET value (how hard it is compared with sitting still).
enum CardioKind: String, CaseIterable, Identifiable {
    case inclineWalk, run, bike, row, stairs, elliptical, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .inclineWalk: return "Incline walk"
        case .run: return "Run"
        case .bike: return "Bike"
        case .row: return "Row"
        case .stairs: return "Stairs"
        case .elliptical: return "Elliptical"
        case .other: return "Other"
        }
    }

    /// Used when there's no speed and incline to go by.
    var met: Double {
        switch self {
        case .inclineWalk: return 6.0
        case .run: return 9.8
        case .bike: return 7.0
        case .row: return 7.3
        case .stairs: return 9.3
        case .elliptical: return 5.0
        case .other: return 6.0
        }
    }

    var isTreadmill: Bool { self == .inclineWalk || self == .run }
}

/// What one rep of a kind of lift costs, on top of what your body burns at rest.
///
/// The numbers are kcal per rep, per kg of body weight (`body`) and per kg of weight lifted (`load`).
/// Bench, incline press, squat, leg press, leg extension, pulldown, curl and triceps come from the oxygen
/// measurements in Reis et al. 2017 ("Energy cost of isolated resistance exercises across low- to
/// high-intensities", PLoS ONE): the slope and intercept of their 12% and 24% loads at 15 reps a minute,
/// less resting energy. Swings come from Hulsey et al. 2012 (16 kg bell, 22 to 25 swings a minute).
/// The rest are placed next to the closest measured lift and are marked as such.
enum LiftCost: String, CaseIterable {
    case squat, legPress, legExtension, press, inclinePress, pull, curl, triceps
    case swing, fullBody, burpee, pushUp, pullUp, dip, bodyRow, calf, core
    /// Counted in seconds, not reps.
    case hold, carry

    var perRep: (body: Double, load: Double) {
        switch self {
        // Measured.
        case .press: return (0.0016, 0.0050)
        case .inclinePress: return (0.0022, 0.0086)
        case .squat: return (0.0059, 0.0085)
        case .legPress: return (0.0015, 0.0039)
        case .legExtension: return (0.0024, 0.0088)
        case .pull: return (0.0008, 0.0068)
        case .curl: return (0.0003, 0.0158)
        case .triceps: return (0.0004, 0.0182)
        case .swing: return (0.0051, 0.0074)
        // A squat and a press, or a squat and a push-up, in one rep.
        case .fullBody: return (0.0081, 0.0171)
        case .burpee: return (0.0114, 0.0085)
        // Compendium: vigorous push-ups are 7.5 METs, at about 20 a minute.
        case .pushUp: return (0.0055, 0.0050)
        // You are the weight on the pulldown or the press.
        case .pullUp: return (0.0076, 0.0068)
        case .dip: return (0.0066, 0.0050)
        case .bodyRow: return (0.0049, 0.0068)
        // Heel raises: Nakagata et al. 2020 measured 0.13 kcal a rep at 66 kg.
        case .calf: return (0.0020, 0.0020)
        // Compendium: crunches and planks are 2.8 METs; crunches at about 20 a minute.
        case .core: return (0.0015, 0.0040)
        case .hold: return (0.0005, 0.0005)
        // Close to a brisk walk, with the weight counted like body weight.
        case .carry: return (0.0011, 0.0011)
        }
    }

    /// The breath you catch after a set costs oxygen too. The lab numbers above were taken during the lift, so
    /// those get 20% more, which brings a whole workout close to the one measured start to finish by
    /// Lytle et al. 2019 (seven lifts, 2 to 3 sets of 8 to 12). The others are averages that already include it.
    var recovery: Double {
        switch self {
        case .swing, .burpee, .pushUp, .calf, .core, .hold, .carry: return 1
        default: return 1.2
        }
    }

    /// Which kind of lift a name is. Order matters: "leg curl" isn't a curl, "split squat" isn't a sit-up.
    static func of(_ exercise: String, kind: LoadKind = .machine) -> LiftCost {
        let n = exercise.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }

        if GymUnits.isTimed(exercise) { return has("carry", "walk") ? .carry : .hold }
        if has("burpee") { return .burpee }
        if has("thruster", "get-up", "get up", "clean and press", "clean & press", "clean and jerk", "man maker") { return .fullBody }
        if has("swing", "snatch", "clean", "high pull") { return .swing }
        if has("calf", "heel raise", "jumping jack") { return .calf }
        if has("push-up", "push up", "pushup") { return .pushUp }
        if has("pull-up", "pull up", "pullup", "chin-up", "chin up", "chinup", "muscle-up") { return .pullUp }
        if has("inverted row", "ring row", "body row") { return .bodyRow }
        if has("crunch", "sit-up", "sit up", "situp", "leg raise", "knee raise", "dead bug", "bird dog", "superman",
               "mountain climber", "russian twist", "ab wheel", "windmill", "woodchop") { return .core }
        if has("leg extension", "leg curl", "hamstring curl", "nordic") { return .legExtension }
        if has("leg press", "hack squat", "hip thrust", "glute bridge", "abduct", "adduct") { return .legPress }
        if has("squat", "deadlift", "lunge", "step-up", "step up", "romanian", "rdl", "good morning") { return .squat }
        if has("tricep", "pushdown", "skull", "kickback") { return .triceps }
        if has("curl", "lateral raise", "front raise", "rear delt", "reverse fly", "halo") { return .curl }
        if has("dip") { return .dip }
        if has("overhead press", "shoulder press", "incline", "military", "arnold", "ohp", "kettlebell press", "push press", "landmine") { return .inclinePress }
        if has("bench", "press", "fly", "pec", "chest") { return .press }
        if has("row", "pull", "shrug") { return .pull }
        return kind == .bodyweight ? .core : .pull
    }
}

/// What the numbers on a set mean for one exercise.
enum GymUnits {
    /// Held or carried for time: the "reps" are seconds.
    static func isTimed(_ exercise: String) -> Bool {
        let n = exercise.lowercased()
        return ["plank", "hollow hold", "wall sit", "l-sit", "dead hang", "farmer", "carry"].contains { n.contains($0) }
    }

    /// "8 reps", "1 rep", "30 sec".
    static func count(_ reps: Int, _ exercise: String) -> String {
        if isTimed(exercise) { return "\(reps) sec" }
        return "\(reps) rep\(reps == 1 ? "" : "s")"
    }

    /// How many times the logged weight you actually move: a dumbbell weight is for each hand, and
    /// one-sided moves are done on both sides.
    static func weightFactor(_ exercise: String, kind: LoadKind) -> Double {
        let n = exercise.lowercased()
        switch kind {
        case .dumbbell:
            let single = ["goblet", "one-arm", "one arm", "single-arm", "single arm", "overhead tricep", "suitcase"]
            return single.contains { n.contains($0) } ? 1 : 2
        case .kettlebell:
            return ["double", "front rack", "thruster", "farmer"].contains { n.contains($0) } ? 2 : 1
        case .barbell, .machine, .bodyweight:
            return 1
        }
    }

    /// Reps are logged for one side and done on both.
    static func sides(_ exercise: String) -> Double {
        let n = exercise.lowercased()
        return ["one-arm", "one arm", "single-arm", "single arm", "single-leg", "single leg", "split squat", "suitcase",
                "kettlebell press", "kettlebell snatch", "kettlebell clean", "windmill", "get-up", "side plank"]
            .contains { n.contains($0) } ? 2 : 1
    }
}

/// Active calories (on top of resting, the way Apple's Move ring counts them), worked out from what you did:
/// every finished set's reps and weight, and the treadmill's speed and incline. How long you rest or
/// stand around doesn't change it.
enum Burn {
    static let weightKey = "pref.bodyWeight"
    static let fallbackWeightLb = 170.0
    static let kgPerLb = 0.45359237

    static var bodyWeightLb: Double {
        let saved = UserDefaults.standard.double(forKey: weightKey)
        return saved > 0 ? saved : fallbackWeightLb
    }

    static var hasBodyWeight: Bool { UserDefaults.standard.double(forKey: weightKey) > 0 }

    /// One set, in kcal.
    static func perSet(_ exercise: String, weight: Double, reps: Int, kind: LoadKind? = nil,
                    bodyLb: Double = Burn.bodyWeightLb) -> Double {
        guard reps > 0 else { return 0 }
        let kind = kind ?? LoadKind.of(exercise)
        let lift = LiftCost.of(exercise, kind: kind)
        let body: Double = lift.perRep.body * bodyLb * kgPerLb
        let load: Double = lift.perRep.load * max(weight, 0) * GymUnits.weightFactor(exercise, kind: kind) * kgPerLb
        let times: Double = Double(reps) * GymUnits.sides(exercise) * lift.recovery
        return (body + load) * times
    }

    /// Every finished set, warm-ups included (they're work too).
    static func lifting(_ sets: [SetLog], bodyLb: Double = Burn.bodyWeightLb) -> Double {
        sets.filter(\.isDone).reduce(0) { total, s in
            total + perSet(s.exercise, weight: s.weight, reps: s.reps, bodyLb: bodyLb)
        }
    }

    /// Cardio with no speed and incline to go by: time on the machine × how hard that machine is.
    static func machine(_ kind: CardioKind, minutes: Double, bodyLb: Double = Burn.bodyWeightLb) -> Double {
        guard minutes > 0 else { return 0 }
        return (kind.met - 1) * 3.5 * bodyLb * kgPerLb / 200 * minutes
    }

    static func cardio(for session: WorkoutSession, until now: Date = Date(), bodyLb: Double = Burn.bodyWeightLb) -> Double {
        let kind = CardioKind(rawValue: session.cardioKindRaw) ?? .other
        let stages = session.treadmill.allStages(at: now)
        if kind.isTreadmill, !stages.isEmpty {
            return stages.reduce(0) { $0 + Treadmill.kcal($1, kind: kind, bodyLb: bodyLb) }
        }
        return machine(kind, minutes: Double(session.cardioMinutes), bodyLb: bodyLb)
    }

    static func estimate(for session: WorkoutSession, until end: Date? = nil, weightLb: Double = Burn.bodyWeightLb) -> Int {
        let now = end ?? session.finishedAt ?? Date()
        let total = lifting(session.allSets, bodyLb: weightLb) + cardio(for: session, until: now, bodyLb: weightLb)
        return Int(total.rounded())
    }

    /// Stored number if the workout is finished, otherwise a live estimate.
    static func calories(for session: WorkoutSession) -> Int {
        session.caloriesBurned ?? estimate(for: session)
    }
}
