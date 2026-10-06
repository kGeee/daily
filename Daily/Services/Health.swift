import Foundation
#if os(iOS)
import HealthKit
#endif

/// Read-only Apple Health: today's steps and last night's sleep. iPhone only (the Mac has no Health data).
enum Health {
    static let enabledKey = "pref.healthOn"
    static let stepGoalKey = "pref.stepGoal"
    static let stepGoalDefault = 8000

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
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
    #else
    static var isAvailable: Bool { false }
    static func requestAccess() async -> Bool { false }
    static func steps(on day: Date) async -> Int? { nil }
    static func sleep(endingOn day: Date) async -> TimeInterval? { nil }
    #endif
}
