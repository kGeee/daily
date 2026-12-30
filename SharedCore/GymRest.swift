import Foundation

/// The rest timer between sets. Lives in the App Group so the Lock Screen card can show it.
struct GymRest: Codable, Equatable {
    var start: Date
    var end: Date
    /// The next set, e.g. "Bench press · 135 × 8".
    var next: String
    /// The workout, e.g. "Back day".
    var workout: String
    /// Seconds left while the workout is paused; the countdown stands still.
    var pausedRemaining: Double? = nil

    var isPaused: Bool { pausedRemaining != nil }

    func isRunning(at date: Date) -> Bool { isPaused || end > date }

    func remaining(at date: Date) -> Double { max(pausedRemaining ?? end.timeIntervalSince(date), 0) }

    /// 1 at the start of the rest, 0 when it's over.
    func level(at date: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(max(remaining(at: date) / total, 0), 1)
    }

    /// Makes the rest end `seconds` from now. The full length grows with it if needed.
    mutating func setRemaining(_ seconds: Double, at now: Date) {
        let total = max(end.timeIntervalSince(start), seconds)
        end = now.addingTimeInterval(seconds)
        start = end.addingTimeInterval(-total)
        if isPaused { pausedRemaining = seconds }
    }

    mutating func pause(at now: Date) {
        guard !isPaused, end > now else { return }
        pausedRemaining = end.timeIntervalSince(now)
    }

    mutating func resume(at now: Date) {
        guard let left = pausedRemaining else { return }
        pausedRemaining = nil
        setRemaining(left, at: now)
    }
}

extension SharedStore {
    private static let activeRestKey = "activeRest"

    static var activeRest: GymRest? {
        get {
            guard let data = defaults.data(forKey: activeRestKey) else { return nil }
            return try? JSONDecoder().decode(GymRest.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: activeRestKey)
            } else {
                defaults.removeObject(forKey: activeRestKey)
            }
        }
    }
}
