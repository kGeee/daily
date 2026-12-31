import Foundation

/// The workout you're in, shared through the App Group so the Lock Screen card can show it and log sets
/// while the phone is locked. The app writes it (`GymSync`); SwiftData stays the real record.
struct GymLive: Codable, Equatable {
    struct PlannedSet: Codable, Equatable, Identifiable {
        var exercise: String
        /// Same as `SetLog.index` (warm-ups are negative).
        var index: Int
        var weight: Double
        var reps: Int
        var isWarmup: Bool = false
        var isDone: Bool = false
        /// The reps are seconds (planks, carries).
        var isTimed: Bool = false
        /// "lb" or "lb each"; empty for bodyweight.
        var unit: String = "lb"
        var symbol: String = "dumbbell.fill"
        /// `LoadKind` raw value, and the plates on one side of a bar, for the drawing on the card.
        var gear: String = "machine"
        var plates: [Double] = []

        var id: String { exercise + "|" + String(index) }

        /// "155 lb", or "" with no weight.
        var load: String {
            guard weight > 0 else { return "" }
            let number = weight == weight.rounded() ? String(Int(weight)) : String(format: "%.1f", weight)
            return unit.isEmpty ? "+" + number + " lb" : number + " " + unit
        }
    }

    struct Finish: Codable, Equatable {
        var at: Date
        var sets: Int
        var calories: Int
        /// "7,440 lb" or "84 reps".
        var moved: String
    }

    /// The session's start date, which is how the app finds it again.
    var session: Date
    /// "Chest day".
    var workout: String
    var restSeconds: Int
    var sets: [PlannedSet]
    /// The set you jumped to in the app; otherwise the first one not done.
    var currentID: String? = nil
    /// Reps picked with − and + on the Lock Screen for the current set.
    var pickedReps: Int? = nil
    var updated: Date
    var pausedAt: Date? = nil
    var pausedSeconds: Double = 0
    var finish: Finish? = nil

    /// Forget a workout nobody touched for this long.
    static let expiry: TimeInterval = 4 * 3600
    /// How long the result stays up after you finish.
    static let resultTime: TimeInterval = 15 * 60

    func isLive(at date: Date) -> Bool {
        if let finish { return date.timeIntervalSince(finish.at) < Self.resultTime }
        return date.timeIntervalSince(updated) < Self.expiry
    }

    var isPaused: Bool { pausedAt != nil }

    /// Elapsed time counts up from here, with pauses left out.
    var clockStart: Date { session.addingTimeInterval(pausedSeconds) }

    var current: PlannedSet? {
        if let currentID, let picked = sets.first(where: { $0.id == currentID && !$0.isDone }) { return picked }
        return sets.first { !$0.isDone }
    }

    /// Reps that Log set would write now.
    var reps: Int { pickedReps ?? current?.reps ?? 0 }

    /// Where a set stands among its exercise's sets: 2 of 3. Warm-ups are counted on their own.
    func position(of set: PlannedSet) -> (number: Int, count: Int) {
        let mine = sets.filter { $0.exercise == set.exercise && $0.isWarmup == set.isWarmup }.sorted { $0.index < $1.index }
        let at = mine.firstIndex { $0.id == set.id } ?? 0
        return (at + 1, max(mine.count, 1))
    }

    /// Exercise names in order.
    var exercises: [String] {
        var seen: Set<String> = []
        return sets.map(\.exercise).filter { seen.insert($0).inserted }
    }

    /// Sets done and planned for each exercise, for the marks along the top.
    var marks: [(done: Int, total: Int)] {
        exercises.map { name in
            let mine = sets.filter { $0.exercise == name && !$0.isWarmup }
            return (mine.filter(\.isDone).count, mine.count)
        }
    }

    mutating func adjust(by delta: Int, at now: Date) {
        guard let current else { return }
        let step = current.isTimed ? delta * 5 : delta
        pickedReps = min(max(reps + step, 1), current.isTimed ? 600 : 100)
        updated = now
    }

    /// Marks the current set done with the picked reps. Nil when it isn't the set the button was drawn for,
    /// so a double tap can't log the next one too.
    mutating func logCurrent(expecting id: String, at now: Date) -> PendingGymSet? {
        guard finish == nil, let set = current, set.id == id,
              let at = sets.firstIndex(where: { $0.id == id && !$0.isDone }) else { return nil }
        let done = max(reps, 1)
        sets[at].isDone = true
        sets[at].reps = done
        // Stay on this exercise if it has sets left, even when you jumped ahead to it.
        currentID = sets.first { $0.exercise == set.exercise && !$0.isDone }?.id
        pickedReps = nil
        updated = now
        return PendingGymSet(session: session, exercise: set.exercise, index: set.index, reps: done, date: now)
    }

    /// "Bench press · 155 lb × 8".
    var nextLabel: String {
        guard let set = current else { return "" }
        let count = set.isTimed ? "\(set.reps) sec" : (set.weight > 0 ? "\(set.reps)" : "\(set.reps) reps")
        return set.exercise + " · " + (set.isWarmup ? "warm-up " : "") + (set.load.isEmpty ? count : set.load + " × " + count)
    }

    mutating func pause(at now: Date) {
        guard pausedAt == nil, finish == nil else { return }
        pausedAt = now
        updated = now
    }

    mutating func resume(at now: Date) {
        guard let from = pausedAt else { return }
        pausedSeconds += max(now.timeIntervalSince(from), 0)
        pausedAt = nil
        updated = now
    }
}

/// A set logged on the Lock Screen, waiting for the app to put it in the workout.
struct PendingGymSet: Codable, Equatable {
    var session: Date
    var exercise: String
    var index: Int
    var reps: Int
    var date: Date
}

extension SharedStore {
    private static let activeGymKey = "activeGym"
    private static let pendingGymSetsKey = "pendingGymSets"

    static var activeGym: GymLive? {
        get {
            guard let data = defaults.data(forKey: activeGymKey) else { return nil }
            return try? JSONDecoder().decode(GymLive.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: activeGymKey)
            } else {
                defaults.removeObject(forKey: activeGymKey)
            }
        }
    }

    static func addPendingGymSet(_ set: PendingGymSet) {
        let list = pendingGymSets() + [set]
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: pendingGymSetsKey) }
    }

    static func pendingGymSets() -> [PendingGymSet] {
        guard let data = defaults.data(forKey: pendingGymSetsKey),
              let list = try? JSONDecoder().decode([PendingGymSet].self, from: data) else { return [] }
        return list
    }

    static func takePendingGymSets() -> [PendingGymSet] {
        let list = pendingGymSets()
        defaults.removeObject(forKey: pendingGymSetsKey)
        return list
    }
}
