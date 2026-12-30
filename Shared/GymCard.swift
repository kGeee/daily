import Foundation

/// The workout as the Lock Screen card and Dynamic Island draw it.
struct GymCard: Codable, Hashable {
    enum Phase: String, Codable {
        /// Ready for the current set (also what a finished rest turns into).
        case lift
        case rest
        case paused
        /// Every planned set is done; finishing happens in the app.
        case allDone
        case finished
    }

    struct Mark: Codable, Hashable {
        var done: Int
        var total: Int
    }

    var phase: Phase
    /// "Chest day".
    var workout: String
    /// Id of the set that Log set writes.
    var setID: String = ""
    var exercise: String = ""
    var symbol: String = "dumbbell.fill"
    /// "155 lb", or "" for bodyweight.
    var load: String = ""
    /// What to draw: `LoadKind` raw value, weight and plates a side.
    var gear: String = ""
    var weight: Double = 0
    var plates: [Double] = []
    var setNumber: Int = 1
    var setCount: Int = 1
    var isWarmup: Bool = false
    var reps: Int = 0
    var isTimed: Bool = false
    var marks: [Mark] = []
    /// Elapsed time counts up from here.
    var clockStart: Date
    /// Elapsed seconds, frozen while paused or finished.
    var elapsed: Double? = nil
    /// "12 sets · 214 cal", once finished.
    var result: String = ""
    /// "7,440 lb", once finished.
    var moved: String = ""

    /// "Set 2 of 3", "Warm-up 1 of 2".
    var setLabel: String { (isWarmup ? "Warm-up " : "Set ") + "\(setNumber) of \(setCount)" }

    /// "8 reps", "30 sec".
    var repsLabel: String { isTimed ? "\(reps) sec" : "\(reps) rep\(reps == 1 ? "" : "s")" }

    /// Short enough for the Dynamic Island: "155 × 8", "12 reps".
    var shortLoad: String {
        guard let number = load.split(separator: " ").first, !load.isEmpty else { return isTimed ? "\(reps)s" : "\(reps) reps" }
        return "\(number) × \(reps)"
    }

    init(live: GymLive, rest: GymRest?, at date: Date) {
        workout = live.workout
        clockStart = live.clockStart
        marks = live.marks.map { Mark(done: $0.done, total: $0.total) }
        if let finish = live.finish {
            phase = .finished
            result = "\(finish.sets) set\(finish.sets == 1 ? "" : "s") · \(finish.calories) cal"
            moved = finish.moved
            elapsed = max(finish.at.timeIntervalSince(live.clockStart), 0)
            return
        }
        if let paused = live.pausedAt {
            phase = .paused
            elapsed = max(paused.timeIntervalSince(live.clockStart), 0)
        } else if let rest, rest.isRunning(at: date) {
            phase = .rest
        } else {
            phase = .lift
        }
        guard let set = live.current else {
            if phase == .lift || phase == .rest { phase = .allDone }
            return
        }
        let place = live.position(of: set)
        setID = set.id
        exercise = set.exercise
        symbol = set.symbol
        load = set.load
        gear = set.gear
        weight = set.weight
        plates = set.plates
        setNumber = place.number
        setCount = place.count
        isWarmup = set.isWarmup
        reps = live.reps
        isTimed = set.isTimed
    }
}
