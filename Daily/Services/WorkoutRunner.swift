import Foundation
import SwiftData
import Observation

/// Runs the workout you're in: which set is next, logging, rest, pausing and finishing. Both workout screens
/// (lifting and the list) work through it, and every change goes to the Lock Screen card too.
@MainActor
@Observable
final class WorkoutRunner {
    let session: WorkoutSession
    /// Mirrors `SharedStore.activeRest` (it can also be changed from the Lock Screen).
    private(set) var rest: GymRest?
    /// Goes up when a rest runs out, for the haptic.
    private(set) var restsFinished = 0
    /// Goes up with every logged set.
    private(set) var logged = 0
    /// The exercise you jumped to.
    private(set) var picked: String?
    /// For Undo; cleared once you change something else.
    private(set) var lastSet: SetLog?
    /// Finished or discarded: nothing goes to the Lock Screen card any more.
    private var isOver = false

    init(session: WorkoutSession) {
        self.session = session
        rest = SharedStore.activeRest
    }

    private var restSeconds: Int {
        UserDefaults.standard.object(forKey: "pref.restSeconds") as? Int ?? 90
    }

    var current: SetLog? {
        WorkoutFlow.current(exercises: session.exercises, sets: session.allSets, picked: picked)
    }

    func sets(of exercise: String) -> [SetLog] { WorkoutFlow.sets(of: exercise, in: session.allSets) }

    var doneSets: [SetLog] { session.allSets.filter { $0.isDone && !$0.isWarmup }.sorted { $0.date < $1.date } }

    // MARK: Logging

    func log(_ set: SetLog, reps: Int, at now: Date = Date()) {
        if session.isPaused { resume(at: now) }
        set.reps = max(reps, 1)
        set.isDone = true
        set.date = now
        afterLogging(set, at: now)
    }

    /// Checked off in the list, with the numbers typed there.
    func toggled(_ set: SetLog, at now: Date = Date()) {
        if set.isDone {
            if session.isPaused { resume(at: now) }
            set.date = now
            afterLogging(set, at: now)
        } else {
            push()
        }
    }

    private func afterLogging(_ set: SetLog, at now: Date) {
        lastSet = set
        logged += 1
        let more = sets(of: set.exercise).contains { !$0.isDone }
        picked = more ? set.exercise : nil
        if current == nil { skipRest() } else { startRest(at: now) }
        push()
        try? session.modelContext?.save()
    }

    func undo() {
        guard let set = lastSet else { return }
        set.isDone = false
        picked = set.exercise
        lastSet = nil
        skipRest()
        push()
    }

    /// Changes the weight of this set and the working sets after it.
    func setWeight(_ weight: Double) {
        guard let set = current, weight >= 0, weight != set.weight else { return }
        if set.isWarmup {
            set.weight = weight
        } else {
            for later in sets(of: set.exercise) where !later.isDone && !later.isWarmup && later.index >= set.index {
                later.weight = weight
            }
        }
        push()
    }

    // MARK: Rest

    private func startRest(at now: Date) {
        let next = GymSync.shared(session, current: current, restSeconds: restSeconds, at: now).nextLabel
        RestController.start(seconds: restSeconds, next: next, workout: session.dayName, at: now)
        takeRest()
    }

    func extendRest() {
        RestController.extend(by: 30)
        takeRest()
    }

    func setRest(_ seconds: Double) {
        RestController.setRemaining(seconds)
        takeRest()
    }

    func skipRest() {
        RestController.stop()
        rest = nil
    }

    private func takeRest() {
        rest = SharedStore.activeRest
        if let rest { watch(rest) }
    }

    /// Clears the rest when it runs out, if it hasn't been changed in the meantime.
    private func watch(_ watched: GymRest) {
        guard !watched.isPaused else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(watched.end.timeIntervalSinceNow, 0)))
            guard let self, self.rest == watched else { return }
            RestController.settle()
            self.rest = nil
            self.restsFinished += 1
        }
    }

    /// Picks up whatever happened while the screen was away: sets logged, a rest skipped or run out.
    func catchUp() {
        guard !isOver else { return }
        if RestController.settle() { restsFinished += 1 }
        if let set = GymSync.merge(into: session) {
            lastSet = set
            logged += 1
            if picked == nil || !sets(of: picked ?? "").contains(where: { !$0.isDone }) {
                picked = sets(of: set.exercise).contains { !$0.isDone } ? set.exercise : nil
            }
        }
        takeRest()
        push()
    }

    // MARK: Pausing

    func pause(at now: Date = Date()) {
        session.pause(at: now)
        RestController.pause(at: now)
        takeRest()
        push()
    }

    func resume(at now: Date = Date()) {
        session.resume(at: now)
        RestController.resume(at: now)
        takeRest()
        push()
    }

    // MARK: Changing the workout

    func jump(to exercise: String) {
        picked = exercise
        lastSet = nil
        push()
    }

    func add(_ exercise: String, history: [SetLog]) {
        session.addExercise(exercise)
        plan(exercise, history: history)
        push()
    }

    /// Swaps the exercise. Sets you've already done move to the new name with their numbers;
    /// otherwise the sets are planned again for the new exercise.
    func swap(_ old: String, for new: String, history: [SetLog]) {
        let pending = session.allSets.filter { $0.exercise == old && !$0.isDone }
        let anyDone = session.allSets.contains { $0.exercise == old && $0.isDone }
        session.swapExercise(old, for: new)
        guard session.exercises.contains(new) else { return }
        if !anyDone {
            for set in pending { drop(set) }
            plan(new, history: history)
        }
        if picked == old { picked = new }
        lastSet = nil
        push()
    }

    func remove(_ exercise: String) {
        for set in session.removeExercise(exercise) { drop(set) }
        if picked == exercise { picked = nil }
        lastSet = nil
        push()
    }

    func move(_ exercise: String, by offset: Int) {
        session.moveExercise(exercise, by: offset)
        push()
    }

    func addSet(to exercise: String) {
        let mine = sets(of: exercise)
        let previous = mine.last { !$0.isWarmup }
        insert(exercise, index: WorkoutFlow.nextIndex(mine), weight: previous?.weight ?? 0,
               reps: previous?.reps ?? (GymUnits.isTimed(exercise) ? 30 : 10))
        push()
    }

    func delete(_ set: SetLog) {
        if lastSet === set { lastSet = nil }
        drop(set)
        push()
    }

    /// Replaces unfinished warm-ups with a ramp up to the first working weight.
    func addWarmups(to exercise: String) {
        let mine = sets(of: exercise), working = mine.filter { !$0.isWarmup }
        guard let work = working.first(where: { !$0.isDone })?.weight ?? working.first?.weight else { return }
        for old in mine where old.isWarmup && !old.isDone { drop(old) }
        let steps = Warmup.plan(workWeight: work, kind: LoadKind.of(exercise), bar: Plates.barWeight)
        // Below any warm-ups you've already done, so every set keeps its own number.
        let lowest = min(mine.filter { $0.isWarmup && $0.isDone }.map(\.index).min() ?? 0, 0)
        for (i, step) in steps.enumerated() {
            insert(exercise, index: lowest + i - steps.count, weight: step.weight, reps: step.reps, isWarmup: true)
        }
        push()
    }

    /// The coach's numbers for the sets you haven't done.
    func apply(_ target: Coach.Target, to exercise: String) {
        for set in sets(of: exercise) where !set.isDone && !set.isWarmup {
            set.weight = target.weight
            set.reps = target.reps
        }
        push()
    }

    private func plan(_ exercise: String, history: [SetLog]) {
        let last = GymHistory.lastSets(for: exercise, excluding: session.persistentModelID, in: history)
        for (index, entry) in Coach.plan(for: exercise, last: last).enumerated() {
            insert(exercise, index: index, weight: entry.weight, reps: entry.reps)
        }
    }

    /// Out of the workout first: a deleted set can stay in the list until the next save.
    private func drop(_ set: SetLog) {
        let store = session.modelContext
        set.session = nil
        store?.delete(set)
    }

    private func insert(_ exercise: String, index: Int, weight: Double, reps: Int, isWarmup: Bool = false) {
        let set = SetLog(exercise: exercise, index: index, weight: weight, reps: reps)
        set.isWarmup = isWarmup
        session.modelContext?.insert(set)
        set.session = session
    }

    // MARK: The end

    func finish(at now: Date = Date()) {
        isOver = true
        skipRest()
        session.finish(at: now)
        try? session.modelContext?.save()
        GymSync.finish(session, at: now)
    }

    func discard() {
        isOver = true
        skipRest()
        GymSync.clear()
        session.modelContext?.delete(session)
    }

    /// Sends the workout to the Lock Screen card.
    func push() {
        guard !isOver else { return }
        GymSync.push(session, current: current, restSeconds: restSeconds)
    }
}
