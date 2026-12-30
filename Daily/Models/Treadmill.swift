import Foundation

/// One stretch at the same speed and incline.
struct TreadmillStage: Codable, Equatable, Identifiable {
    var id = UUID()
    var seconds: Double
    var mph: Double
    /// Percent grade, as the treadmill shows it.
    var incline: Double

    var miles: Double { mph * seconds / 3600 }
    /// Feet climbed.
    var climb: Double { miles * 5280 * sin(atan(incline / 100)) }
}

/// Treadmill math. Oxygen use follows the American College of Sports Medicine's walking and running
/// equations: speed in meters a minute, incline as a fraction, 5 kcal for each liter of oxygen.
enum Treadmill {
    static let speeds: ClosedRange<Double> = 0.5...12
    static let inclines: ClosedRange<Double> = 0...40
    /// What the angle picture covers; steeper goes through the + button.
    static let drawnIncline: Double = 15

    /// 12% is 6.8°.
    static func degrees(_ incline: Double) -> Double { atan(incline / 100) * 180 / .pi }

    /// The walking equation is meant for about 1.9 to 3.7 mph and the running one for over 5.
    /// In between, what you said you're doing decides.
    static func isRunning(mph: Double, kind: CardioKind) -> Bool {
        if mph <= 3.7 { return false }
        if mph > 5 { return true }
        return kind == .run
    }

    /// Oxygen for the work itself in ml per kg per minute. (The equations add 3.5 for resting, left out here
    /// because calories are counted on top of resting.)
    static func activeOxygen(mph: Double, incline: Double, running: Bool) -> Double {
        let speed: Double = mph * 26.8
        let grade: Double = incline / 100
        if running { return 0.2 * speed + 0.9 * speed * grade }
        return 0.1 * speed + 1.8 * speed * grade
    }

    static func kcal(_ stage: TreadmillStage, kind: CardioKind, bodyLb: Double) -> Double {
        guard stage.seconds > 0, stage.mph > 0 else { return 0 }
        let oxygen = activeOxygen(mph: stage.mph, incline: stage.incline, running: isRunning(mph: stage.mph, kind: kind))
        let perMinute: Double = oxygen * bodyLb * Burn.kgPerLb / 1000 * 5
        return perMinute * stage.seconds / 60
    }

    static func snapSpeed(_ mph: Double) -> Double {
        min(max((mph * 10).rounded() / 10, speeds.lowerBound), speeds.upperBound)
    }

    static func snapIncline(_ incline: Double) -> Double {
        min(max((incline * 2).rounded() / 2, inclines.lowerBound), inclines.upperBound)
    }
}

/// The treadmill part of a workout: finished stretches, plus one that's running now.
/// Changing speed or incline while it runs starts a new stretch, so the calories follow what you did.
struct TreadmillLog: Codable, Equatable {
    var stages: [TreadmillStage] = []
    /// Where the dials are.
    var mph: Double = 3.0
    var incline: Double = 5
    /// Set while it's running.
    var startedAt: Date? = nil
    /// It was running when the workout was paused, so it goes on when you resume.
    var isHeld: Bool = false

    var isRunning: Bool { startedAt != nil }

    /// Finished stretches and the running one as of `now`.
    func allStages(at now: Date) -> [TreadmillStage] {
        guard let startedAt, now > startedAt else { return stages }
        return stages + [TreadmillStage(seconds: now.timeIntervalSince(startedAt), mph: mph, incline: incline)]
    }

    func seconds(at now: Date) -> Double { allStages(at: now).reduce(0) { $0 + $1.seconds } }
    func miles(at now: Date) -> Double { allStages(at: now).reduce(0) { $0 + $1.miles } }
    func climb(at now: Date) -> Double { allStages(at: now).reduce(0) { $0 + $1.climb } }

    mutating func start(at now: Date) {
        guard startedAt == nil else { return }
        startedAt = now
        isHeld = false
    }

    mutating func stop(at now: Date) {
        if let startedAt, now > startedAt {
            add(seconds: now.timeIntervalSince(startedAt), mph: mph, incline: incline)
        }
        startedAt = nil
        isHeld = false
    }

    mutating func hold(at now: Date) {
        guard isRunning else { return }
        stop(at: now)
        isHeld = true
    }

    mutating func resume(at now: Date) {
        if isHeld { start(at: now) }
    }

    mutating func setDials(mph newMph: Double, incline newIncline: Double, at now: Date) {
        let m = Treadmill.snapSpeed(newMph), i = Treadmill.snapIncline(newIncline)
        guard m != mph || i != incline else { return }
        // A stretch of a few seconds is just you turning the dial.
        if let startedAt, now.timeIntervalSince(startedAt) >= 10 {
            stop(at: now)
            mph = m
            incline = i
            start(at: now)
        } else {
            mph = m
            incline = i
        }
    }

    /// Adds a finished stretch, joined to the last one when nothing changed.
    mutating func add(seconds: Double, mph: Double, incline: Double) {
        guard seconds >= 1 else { return }
        if let last = stages.last, last.mph == mph, last.incline == incline {
            stages[stages.count - 1].seconds += seconds
        } else {
            stages.append(TreadmillStage(seconds: seconds, mph: mph, incline: incline))
        }
    }
}
