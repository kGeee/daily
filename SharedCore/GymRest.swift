import Foundation

/// The rest timer between sets. Lives in the App Group so the Lock Screen card can show it.
struct GymRest: Codable, Equatable {
    var start: Date
    var end: Date
    /// The next set, e.g. "Bench press · 135 × 8".
    var next: String
    /// The workout, e.g. "Back day".
    var workout: String

    func isRunning(at date: Date) -> Bool { end > date }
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
