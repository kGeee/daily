import Foundation
#if os(iOS)
import HealthKit
#endif

/// Apple Health: reads today's steps and last night's sleep, and (if you turn it on) saves finished
/// workouts. iPhone only (the Mac has no Health data).
enum Health {
    static let enabledKey = "pref.healthOn"
    static let saveWorkoutsKey = "pref.healthWorkouts"
    static let stepGoalKey = "pref.stepGoal"
    static let stepGoalDefault = 8000

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var savesWorkouts: Bool { UserDefaults.standard.bool(forKey: saveWorkoutsKey) }
    static var stepGoal: Int {
        let v = UserDefaults.standard.integer(forKey: stepGoalKey)
        return v > 0 ? v : stepGoalDefault
    }

    /// Total time covered by possibly-overlapping intervals (an Apple Watch and an iPhone often both
    /// record the same sleep), in seconds.
    static func mergedDuration(_ intervals: [(start: Date, end: Date)]) -> TimeInterval {
        let sorted = intervals.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var total: TimeInterval = 0
        var current: (start: Date, end: Date)?
        for i in sorted {
            if let c = current, i.start <= c.end {
                current = (c.start, max(c.end, i.end))
            } else {
                if let c = current { total += c.end.timeIntervalSince(c.start) }
                current = i
            }
        }
        if let c = current { total += c.end.timeIntervalSince(c.start) }
        return total
    }

    /// "7h 20m".
    static func sleepLabel(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    #if os(iOS)
    private static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Asks to read steps and sleep. Health doesn't tell apps whether reading was allowed, so this only
    /// reports whether the request went through.
    static func requestAccess() async -> Bool {
        guard isAvailable,
              let steps = HKObjectType.quantityType(forIdentifier: .stepCount),
              let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: [steps, sleep])
            return true
        } catch {
            return false
        }
    }

    /// Steps on the given day (midnight to now, or to midnight for past days).
    static func steps(on day: Date) async -> Int? {
        guard isAvailable, let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return nil }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: min(end, Date()))
        let query = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: predicate),
                                                options: .cumulativeSum)
        guard let result = try? await query.result(for: store),
              let sum = result.sumQuantity() else { return nil }
        return Int(sum.doubleValue(for: .count()))
    }

    /// Time asleep the night before `day` (6 PM the previous evening to noon).
    static func sleep(endingOn day: Date) async -> TimeInterval? {
        guard isAvailable, let type = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }
        let cal = Calendar.current
        let morning = cal.startOfDay(for: day)
        guard let from = cal.date(byAdding: .hour, value: -6, to: morning),
              let to = cal.date(byAdding: .hour, value: 12, to: morning) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: predicate)],
                                            sortDescriptors: [])
        guard let samples = try? await query.result(for: store) else { return nil }
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let intervals = samples.filter { asleep.contains($0.value) }.map { (start: $0.startDate, end: $0.endDate) }
        let total = mergedDuration(intervals)
        return total > 0 ? total : nil
    }
    // MARK: Saving workouts

    private static var energyType: HKQuantityType? { HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) }

    /// Asks to save workouts and the calories they burned.
    static func requestWorkoutAccess() async -> Bool {
        guard isAvailable, let energy = energyType else { return false }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType(), energy], read: [])
            return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        } catch {
            return false
        }
    }

    static var canSaveWorkouts: Bool {
        isAvailable && store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    /// Writes one workout (with its calories) to Health. Returns true when it was saved.
    static func save(_ workout: HealthWorkout) async -> Bool {
        guard canSaveWorkouts, workout.end > workout.start else { return false }
        let config = HKWorkoutConfiguration()
        config.activityType = workout.kind.activityType
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await step { done in builder.beginCollection(withStart: workout.start, completion: done) }
            if workout.calories > 0, let energy = energyType {
                let sample = HKQuantitySample(type: energy,
                                              quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double(workout.calories)),
                                              start: workout.start, end: workout.end)
                try await step { done in builder.add([sample], completion: done) }
            }
            try await step { done in builder.endCollection(withEnd: workout.end, completion: done) }
            let saved: Bool = try await withCheckedThrowingContinuation { cont in
                builder.finishWorkout { result, error in
                    if let error { cont.resume(throwing: error) } else { cont.resume(returning: result != nil) }
                }
            }
            return saved
        } catch {
            return false
        }
    }

    /// Wraps HealthKit's (success, error) callbacks.
    private static func step(_ body: (@escaping (Bool, Error?) -> Void) -> Void) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            body { ok, error in
                if let error { cont.resume(throwing: error) }
                else if !ok { cont.resume(throwing: HealthSaveError.failed) }
                else { cont.resume() }
            }
        }
    }

    enum HealthSaveError: Error { case failed }
    #else
    static func requestWorkoutAccess() async -> Bool { false }
    static var canSaveWorkouts: Bool { false }
    static func save(_ workout: HealthWorkout) async -> Bool { false }
    static var isAvailable: Bool { false }
    static func requestAccess() async -> Bool { false }
    static func steps(on day: Date) async -> Int? { nil }
    static func sleep(endingOn day: Date) async -> TimeInterval? { nil }
    #endif
}

/// A finished workout, as Health will record it.
struct HealthWorkout: Equatable {
    var start: Date
    var end: Date
    var calories: Int
    var kind: HealthWorkoutKind

    init(start: Date, end: Date, calories: Int, kind: HealthWorkoutKind) {
        self.start = start
        self.end = end
        self.calories = calories
        self.kind = kind
    }

    /// Nil while the workout is still going.
    init?(session: WorkoutSession) {
        guard let end = session.finishedAt else { return nil }
        let lifted = session.allSets.contains { $0.isDone && !$0.isWarmup }
        self.init(start: session.date, end: end, calories: Burn.calories(for: session),
                  kind: .from(liftedSets: lifted, cardioMinutes: session.cardioMinutes, cardioKind: session.cardioKindRaw))
    }
}

/// The Health workout type: strength, or the cardio you did if that's all there was.
enum HealthWorkoutKind: String, Equatable {
    case strength, walking, running, cycling, rowing, stairs, elliptical, mixedCardio

    static func from(liftedSets: Bool, cardioMinutes: Int, cardioKind: String) -> HealthWorkoutKind {
        guard !liftedSets, cardioMinutes > 0 else { return .strength }
        switch CardioKind(rawValue: cardioKind) {
        case .inclineWalk: return .walking
        case .run: return .running
        case .bike: return .cycling
        case .row: return .rowing
        case .stairs: return .stairs
        case .elliptical: return .elliptical
        case .other, .none: return .mixedCardio
        }
    }

    #if os(iOS)
    var activityType: HKWorkoutActivityType {
        switch self {
        case .strength: return .traditionalStrengthTraining
        case .walking: return .walking
        case .running: return .running
        case .cycling: return .cycling
        case .rowing: return .rowing
        case .stairs: return .stairClimbing
        case .elliptical: return .elliptical
        case .mixedCardio: return .mixedCardio
        }
    }
    #endif
}

/// Saves a finished workout to Health once, if that's turned on.
@MainActor
enum WorkoutHealthSaver {
    static func saveIfNeeded(_ session: WorkoutSession) {
        guard Health.savesWorkouts, session.healthSavedAt == nil,
              let workout = HealthWorkout(session: session) else { return }
        session.healthSavedAt = Date()
        Task {
            if !(await Health.save(workout)) { session.healthSavedAt = nil }
        }
    }
}
