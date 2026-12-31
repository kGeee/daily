import Foundation
import simd

/// How a rep should look: a side-view skeleton posed at the start and end of the rep, plus cues.
/// Angles are in degrees from straight ahead (+x), counterclockwise; the figure faces +x.
enum FormMove: String, CaseIterable, Identifiable {
    case squat, bench, rdl, overheadPress, curl, pushUp, pullUp, row
    var id: String { rawValue }

    /// The move to show for an exercise name, if there is one.
    static func match(_ exercise: String) -> FormMove? {
        let n = exercise.lowercased()
        if n.contains("leg curl") || n.contains("leg press") || n.contains("split squat") || n.contains("upright row")
            || n.contains("seated") || n.contains("cable") || n.contains("kettlebell") || n.contains("gorilla")
            || n.contains("inverted") || n.contains("pike") || n.contains("jump") { return nil }
        if n.contains("push-up") || n.contains("push up") || n.contains("pushup") { return .pushUp }
        if n.contains("pull-up") || n.contains("pull up") || n.contains("pullup") || n.contains("chin-up")
            || n.contains("chin up") || n.contains("chinup") { return .pullUp }
        // A plain deadlift starts from the floor with the hips low, so it isn't the Romanian guide.
        if n.contains("romanian") || n.contains("rdl") || n.contains("stiff") { return .rdl }
        if n.contains("deadlift") { return nil }
        if n.contains("squat") { return .squat }
        if n.contains("overhead press") || n.contains("shoulder press") || n.contains("military") || n == "ohp" { return .overheadPress }
        if n.contains("bench") || n.contains("chest press") || n.contains("dumbbell press") { return .bench }
        if n.contains("curl") { return .curl }
        if n.contains("row") { return .row }
        return nil
    }

    var title: String {
        switch self {
        case .squat: return "Squat"
        case .bench: return "Bench press"
        case .rdl: return "Romanian deadlift"
        case .overheadPress: return "Overhead press"
        case .curl: return "Bicep curl"
        case .pushUp: return "Push-up"
        case .pullUp: return "Pull-up"
        case .row: return "Barbell row"
        }
    }

    /// Seconds from start to end of the rep, and back.
    var tempo: (there: Double, back: Double) {
        switch self {
        case .squat, .bench, .rdl, .pushUp: return (2, 1)
        case .overheadPress, .pullUp, .row: return (1, 2)
        case .curl: return (1, 2)
        }
    }

    var tempoLabel: String {
        let t = tempo
        switch self {
        case .squat, .bench, .rdl, .pushUp: return "\(Int(t.there))s down · \(Int(t.back))s up"
        case .overheadPress, .pullUp: return "\(Int(t.there))s up · \(Int(t.back))s down"
        case .curl, .row: return "\(Int(t.there))s pull · \(Int(t.back))s lower"
        }
    }

    var cues: [String] {
        switch self {
        case .squat: return ["Feet shoulder-width, bar over the middle of your foot the whole way",
                             "Break at hips and knees together; knees track over your toes",
                             "Go down until hips are level with knees, chest stays up",
                             "Drive up through the whole foot, squeeze glutes at the top"]
        case .bench: return ["Shoulder blades pinched and down, feet flat on the floor",
                             "Lower to the bottom of your chest, elbows about 45° from your body",
                             "Touch lightly, don't bounce",
                             "Press back up and slightly toward your face"]
        case .rdl: return ["Soft knees, then push your hips straight back",
                           "Keep the bar touching your legs and your back flat",
                           "Stop when you feel a hamstring stretch (around mid-shin)",
                           "Stand up by driving hips forward, don't lean back"]
        case .overheadPress: return ["Bar on your front shoulders, elbows slightly in front",
                                     "Squeeze glutes and brace so your lower back doesn't arch",
                                     "Move your head back, press straight up, then head through",
                                     "Lock out with the bar over your mid-foot"]
        case .curl: return ["Elbows pinned to your sides",
                            "Curl up without swinging your body",
                            "Squeeze at the top",
                            "Lower slowly all the way down"]
        case .pushUp: return ["Hands under shoulders, body in one straight line",
                              "Lower until your chest is just above the floor",
                              "Elbows about 45° from your body, not flared",
                              "Push the floor away; hips rise with your shoulders"]
        case .pullUp: return ["Start from a full hang, shoulders pulled down",
                              "Drive elbows down toward your ribs",
                              "Chin over the bar without kicking",
                              "Lower under control to a straight-arm hang"]
        case .row: return ["Hinge to about 30–45°, flat back, soft knees",
                           "Pull the bar to your lower ribs, elbows back",
                           "Keep your torso still: no jerking up",
                           "Lower until your arms are straight"]
        }
    }

    /// What the figure holds or uses.
    enum Prop { case barbell, dumbbells, none }
    var prop: Prop {
        switch self {
        case .squat, .bench, .rdl, .overheadPress, .row: return .barbell
        case .curl: return .dumbbells
        case .pushUp, .pullUp: return .none
        }
    }

    var hasBench: Bool { self == .bench }
    var hasPullUpBar: Bool { self == .pullUp }

    /// Start of the rep (shown when paused).
    var start: FormPose {
        switch self {
        case .squat: return .init(shin: 90, thigh: 90, torso: 90, upperArm: -120, forearm: 75)
        case .bench: return .init(shin: 100, thigh: 187, torso: 180, upperArm: 90, forearm: 90, anchor: .hip, at: [0, 0.42])
        case .rdl: return .init(shin: 90, thigh: 90, torso: 90, upperArm: -95, forearm: -95)
        case .overheadPress: return .init(shin: 90, thigh: 90, torso: 90, upperArm: -40, forearm: 100)
        case .curl: return .init(shin: 90, thigh: 90, torso: 90, upperArm: -90, forearm: -90)
        case .pushUp: return .init(shin: 23.6, thigh: 23.6, torso: 23.6, upperArm: -90, forearm: -90)
        case .pullUp: return .init(shin: 90, thigh: 90, torso: 90, upperArm: 90, forearm: 90, anchor: .wrist, at: [0, 2.25])
        case .row: return .init(shin: 80, thigh: 115, torso: 30, upperArm: -90, forearm: -90)
        }
    }

    /// End of the rep (bottom of a squat, top of a curl…).
    var end: FormPose {
        switch self {
        case .squat: return .init(shin: 60, thigh: 170, torso: 50, upperArm: -160, forearm: 35)
        case .bench: return .init(shin: 100, thigh: 187, torso: 180, upperArm: -70, forearm: 90, anchor: .hip, at: [0, 0.42])
        case .rdl: return .init(shin: 85, thigh: 120, torso: 25, upperArm: -110, forearm: -110)
        case .overheadPress: return .init(shin: 90, thigh: 90, torso: 90, upperArm: 90, forearm: 90)
        case .curl: return .init(shin: 90, thigh: 90, torso: 90, upperArm: -95, forearm: 80)
        case .pushUp: return .init(shin: 5, thigh: 5, torso: 5, upperArm: -199, forearm: -53)
        case .pullUp: return .init(shin: 90, thigh: 90, torso: 90, upperArm: 5, forearm: 141, anchor: .wrist, at: [0, 2.25])
        case .row: return .init(shin: 80, thigh: 115, torso: 30, upperArm: -182, forearm: -53)
        }
    }

    /// Hands stay on the floor through the rep (the elbows bend to make it work).
    var plantsHands: Bool { self == .pushUp }

    /// The figure partway through the rep (0 = start, 1 = end).
    func skeleton(at blend: Double) -> FormSkeleton {
        let pose = FormPose.mix(start, end, blend)
        guard plantsHands else { return FormSkeleton(pose) }
        return FormSkeleton(pose, handsAt: FormSkeleton(start).wrist, elbowBend: -1)
    }

    /// 0 at the start pose, 1 at the end pose, for a time in seconds (loops: there, pause, back, pause).
    func blend(at time: Double) -> Double {
        let t = tempo
        let hold = 0.4, rest = 0.6
        let cycle = t.there + hold + t.back + rest
        let x = time.truncatingRemainder(dividingBy: cycle)
        let raw: Double
        if x < t.there { raw = x / t.there }
        else if x < t.there + hold { raw = 1 }
        else if x < t.there + hold + t.back { raw = 1 - (x - t.there - hold) / t.back }
        else { raw = 0 }
        return raw * raw * (3 - 2 * raw)
    }
}

struct FormPose: Equatable {
    enum Anchor: Equatable { case ankle, hip, wrist }

    var shin: Double
    var thigh: Double
    var torso: Double
    var upperArm: Double
    var forearm: Double
    /// Which joint stays put, and where (side-view x, y in meters).
    var anchor: Anchor = .ankle
    var at: SIMD2<Double> = [0, 0]

    static func mix(_ a: FormPose, _ b: FormPose, _ t: Double) -> FormPose {
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return FormPose(shin: m(a.shin, b.shin), thigh: m(a.thigh, b.thigh), torso: m(a.torso, b.torso),
                        upperArm: m(a.upperArm, b.upperArm), forearm: m(a.forearm, b.forearm),
                        anchor: a.anchor, at: a.at + (b.at - a.at) * t)
    }
}

/// Side-view joint positions for a pose.
struct FormSkeleton: Equatable {
    static let shin = 0.45, thigh = 0.45, torso = 0.55, upperArm = 0.30, forearm = 0.28, neck = 0.2, foot = 0.2

    var ankle, knee, hip, shoulder, head, elbow, wrist, toe: SIMD2<Double>

    /// With `handsAt`, the arm is solved to reach that point (two-bone IK); `elbowBend` picks which way the elbow folds.
    init(_ pose: FormPose, handsAt: SIMD2<Double>? = nil, elbowBend: Double = 1) {
        func dir(_ deg: Double) -> SIMD2<Double> { let r = deg * .pi / 180; return [cos(r), sin(r)] }
        var ankle: SIMD2<Double> = [0, 0]
        var knee = ankle + Self.shin * dir(pose.shin)
        var hip = knee + Self.thigh * dir(pose.thigh)
        var shoulder = hip + Self.torso * dir(pose.torso)
        var elbow = shoulder + Self.upperArm * dir(pose.upperArm)
        var wrist = elbow + Self.forearm * dir(pose.forearm)
        let anchorPoint: SIMD2<Double>
        switch pose.anchor {
        case .ankle: anchorPoint = ankle
        case .hip: anchorPoint = hip
        case .wrist: anchorPoint = wrist
        }
        let shift = pose.at - anchorPoint
        ankle += shift; knee += shift; hip += shift; shoulder += shift; elbow += shift; wrist += shift
        self.ankle = ankle
        self.knee = knee
        self.hip = hip
        self.shoulder = shoulder
        self.elbow = elbow
        self.wrist = wrist
        if let hand = handsAt {
            let solved = Self.reach(from: shoulder, to: hand, bend: elbowBend)
            self.elbow = solved.elbow
            self.wrist = solved.wrist
        }
        self.head = shoulder + Self.neck * dir(pose.torso)
        // Feet flat with toes forward when upright; lying face down (push-up), the feet point back along the floor.
        self.toe = ankle + (pose.shin < 45 ? SIMD2<Double>(-Self.foot * 0.6, 0) : SIMD2<Double>(Self.foot, 0))
    }

    var all: [SIMD2<Double>] { [ankle, knee, hip, shoulder, head, elbow, wrist, toe] }

    /// Elbow and hand for an arm reaching from the shoulder toward a point (as close as the arm allows).
    static func reach(from shoulder: SIMD2<Double>, to target: SIMD2<Double>, bend: Double) -> (elbow: SIMD2<Double>, wrist: SIMD2<Double>) {
        let delta = target - shoulder
        let full = simd_length(delta)
        let d = min(max(full, abs(upperArm - forearm) + 1e-6), upperArm + forearm - 1e-6)
        let angle = atan2(delta.y, delta.x)
        let c = (upperArm * upperArm + d * d - forearm * forearm) / (2 * upperArm * d)
        let a = angle + bend * acos(min(max(c, -1), 1))
        let elbow = shoulder + upperArm * SIMD2<Double>(cos(a), sin(a))
        let direction = full > 0 ? delta / full : SIMD2<Double>(1, 0)
        let wrist = shoulder + d * direction
        return (elbow, wrist)
    }
}
