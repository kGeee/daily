import Foundation
import SwiftData

/// Keeps the shared copy of the workout (`SharedStore.activeGym`, what the Lock Screen card shows and logs to)
/// in step with SwiftData.
@MainActor
enum GymSync {
    /// Moves sets logged on the Lock Screen into the workout. Returns the last one, if any.
    @discardableResult
    static func merge(into session: WorkoutSession, at now: Date = Date()) -> SetLog? {
        var last: SetLog?
        for pending in SharedStore.takePendingGymSets() {
            guard isSame(pending.session, session.date),
                  let set = session.allSets.first(where: { $0.exercise == pending.exercise && $0.index == pending.index }),
                  !set.isDone else { continue }
            set.reps = pending.reps
            set.isDone = true
            set.date = pending.date
            last = set
        }
        // Resumed from the Lock Screen.
        if session.isPaused, let live = SharedStore.activeGym, isSame(live.session, session.date), !live.isPaused {
            session.resume(at: live.updated)
        }
        if last != nil { try? session.modelContext?.save() }
        return last
    }

    /// The shared copy of a workout.
    static func shared(_ session: WorkoutSession, current: SetLog?, restSeconds: Int, at now: Date = Date()) -> GymLive {
        var planned: [GymLive.PlannedSet] = []
        for exercise in session.exercises {
            let kind = LoadKind.of(exercise)
            for set in WorkoutFlow.sets(of: exercise, in: session.allSets) {
                var item = GymLive.PlannedSet(exercise: exercise, index: set.index, weight: set.weight, reps: set.reps)
                item.isWarmup = set.isWarmup
                item.isDone = set.isDone
                item.isTimed = GymUnits.isTimed(exercise)
                item.unit = kind == .dumbbell ? "lb each" : (kind == .bodyweight ? "" : "lb")
                item.symbol = kind.symbol
                item.gear = kind.rawValue
                if kind == .barbell {
                    item.plates = Plates.perSide(total: set.weight, bar: Plates.barWeight)?.plates ?? []
                }
                planned.append(item)
            }
        }
        var live = GymLive(session: session.date, workout: session.dayName, restSeconds: restSeconds, sets: planned, updated: now)
        live.currentID = current.map { $0.exercise + "|" + String($0.index) }
        live.pausedAt = session.pausedAt
        live.pausedSeconds = session.pausedSeconds
        return live
    }

    static func push(_ session: WorkoutSession, current: SetLog?, restSeconds: Int, at now: Date = Date()) {
        guard session.finishedAt == nil else { return }
        var next = shared(session, current: current, restSeconds: restSeconds, at: now)
        // Keep reps picked on the Lock Screen while the set is still the same.
        if let old = SharedStore.activeGym, isSame(old.session, session.date), old.current?.id == next.current?.id {
            next.pickedReps = old.pickedReps
        }
        SharedStore.activeGym = next
        Task { await NowActivity.sync() }
    }

    /// Leaves the result on the Lock Screen for a while.
    static func finish(_ session: WorkoutSession, at now: Date = Date()) {
        var live = shared(session, current: nil, restSeconds: 0, at: now)
        let done = session.allSets.filter { $0.isDone && !$0.isWarmup }
        live.finish = GymLive.Finish(at: now, sets: done.count, calories: Burn.calories(for: session),
                                     moved: WorkoutTotals(done).label)
        SharedStore.activeGym = live
        Task { await NowActivity.sync() }
    }

    static func clear() {
        SharedStore.activeGym = nil
        _ = SharedStore.takePendingGymSets()
        Task { await NowActivity.sync() }
    }

    /// Dates survive JSON to well under a second.
    private static func isSame(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 0.5 }
}
