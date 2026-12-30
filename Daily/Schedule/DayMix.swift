import Foundation

/// Your week without kinds of day: which days you train, and how you travel there and back. The app still
/// keeps kinds of day underneath; this finds or makes the one that fits, so nobody has to pick a "gym day".
///
/// Weekdays count like `DayPlanner.pattern`: 0 is Monday, 6 is Sunday.
enum DayMix {
    /// When training starts on a weekday, or nil for a rest day.
    static func training(on weekday: Int, defaults: UserDefaults = .standard) -> ClockTime? { nil }

    /// Turns training on (at a time) or off for a weekday, keeping that day's travel.
    static func setTraining(_ time: ClockTime?, on weekday: Int, defaults: UserDefaults = .standard) {}

    /// How you get to work and back on a weekday. Nil is a day with no commute; `.remote` is working from home.
    static func travel(on weekday: Int, defaults: UserDefaults = .standard) -> (out: CommuteMode, back: CommuteMode)? { nil }

    /// Changes one side of a weekday's travel, keeping its training.
    static func setTravel(out: CommuteMode, back: CommuteMode, on weekday: Int, defaults: UserDefaults = .standard) {}

    /// The ways of travelling you've turned on.
    static func modes(defaults: UserDefaults = .standard) -> [CommuteMode] { [] }

    /// Turns a way of travelling on or off. Days using one that's turned off move to the first one left.
    static func setModes(_ modes: [CommuteMode], defaults: UserDefaults = .standard) {}
}
