import Foundation
import CoreGraphics

/// The little figures that do each exercise: 67 moves in `Daily/Resources/moves.json`.
///
/// A pose is a set of named numbers and points. Points are in meters with the floor at 0 and the figure facing
/// right; angles are degrees from straight ahead, counterclockwise (the same way round as `FormGuide`).
/// Side view: `hip` + `t` (torso angle), feet at `f` or legs as angles `l`, hands at `h` or arms as angles `a`;
/// the far side uses the same names with a 2. Front view (`front`): joints are given and mirrored.
struct MoveFigure: Decodable, Identifiable {
    var name: String
    var group: String
    /// Equipment, or the muscles for kettlebell and bodyweight moves.
    var detail: String
    /// Added with the kettlebell and bodyweight moves.
    var isNew: Bool
    var front: Bool?
    var cues: [String]
    /// Where the form was checked.
    var source: String
    /// "30 s hold".
    var timed: String?
    /// What's in the hands: bb, db, kb…
    var hold: String?
    var bench: String?
    var gear: String?
    var cable: [Double]?
    var cables: [Double]?
    /// Weight only in the near or the far hand.
    var near: Bool?
    var far: Bool?
    /// The figure walks, so the view follows it.
    var follow: Bool?
    var start: MovePose
    var frames: [Frame]

    var id: String { name }

    struct Frame: Decodable {
        /// Seconds to get to the pose, then to stay in it.
        var move: Double
        var hold: Double
        var pose: MovePose
    }

    var duration: Double { frames.reduce(0) { $0 + $1.move + $1.hold } }

    /// The pose at a time in the loop.
    func pose(at time: Double) -> MovePose {
        let total = duration
        guard total > 0 else { return start }
        var x = time.truncatingRemainder(dividingBy: total)
        if x < 0 { x += total }
        var previous = start
        for frame in frames {
            if x < frame.move {
                let r = x / frame.move
                return MovePose.blend(previous, frame.pose, r * r * (3 - 2 * r))
            }
            x -= frame.move
            if x < frame.hold { return frame.pose }
            x -= frame.hold
            previous = frame.pose
        }
        return frames.last?.pose ?? start
    }

    /// A still that shows the hard part of the move.
    var stillTime: Double { frames.first.map { $0.move } ?? 0 }
}

struct MovePose: Decodable, Equatable {
    var values: [String: [Double]]

    private enum Value: Decodable {
        case one(Double)
        case many([Double])

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let n = try? c.decode(Double.self) { self = .one(n) } else { self = .many(try c.decode([Double].self)) }
        }
    }

    init(values: [String: [Double]]) { self.values = values }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: Value].self)
        values = raw.mapValues { value in
            switch value {
            case .one(let n): return [n]
            case .many(let list): return list
            }
        }
    }

    func number(_ key: String) -> Double? { values[key]?.first }

    func pair(_ key: String) -> CGPoint? {
        guard let v = values[key], v.count == 2 else { return nil }
        return CGPoint(x: v[0], y: v[1])
    }

    /// Head tilt, back curve and toes start from 0 when a move only sets them later.
    private static let zeroes = ["hd", "cv", "toe"]

    static func blend(_ a: MovePose, _ b: MovePose, _ t: Double) -> MovePose {
        var from = a.values
        for key in zeroes where from[key] == nil && b.values[key] != nil {
            // With the legs given as angles, no toe value means "square to the shin", not 0.
            if key == "toe" && from["l"] != nil { continue }
            from[key] = [0]
        }
        var out = from
        for (key, old) in from {
            guard let new = b.values[key], new.count == old.count else { continue }
            out[key] = zip(old, new).map { $0 + ($1 - $0) * t }
        }
        return MovePose(values: out)
    }
}

/// Where every joint is for a pose. The far side has a 2.
struct MoveJoints {
    var hip = CGPoint.zero, shoulder = CGPoint.zero, head = CGPoint.zero
    var knee = CGPoint.zero, foot = CGPoint.zero, elbow = CGPoint.zero, hand = CGPoint.zero
    var knee2 = CGPoint.zero, foot2 = CGPoint.zero, elbow2 = CGPoint.zero, hand2 = CGPoint.zero
    /// Which way the feet point.
    var toe = 0.0, toe2 = 0.0
    /// Front view only: each shoulder and hip joint.
    var shoulderA = CGPoint.zero, shoulderB = CGPoint.zero, hipA = CGPoint.zero, hipB = CGPoint.zero

    static let shin = 0.45, thigh = 0.45, torso = 0.55, upperArm = 0.30, forearm = 0.28

    var all: [CGPoint] { [hip, shoulder, head, knee, knee2, foot, foot2, elbow, elbow2, hand, hand2] }

    static func polar(_ p: CGPoint, _ degrees: Double, _ length: Double) -> CGPoint {
        let r = degrees * .pi / 180
        return CGPoint(x: Double(p.x) + length * cos(r), y: Double(p.y) + length * sin(r))
    }

    static func angle(_ a: CGPoint, _ b: CGPoint) -> Double {
        atan2(Double(b.y - a.y), Double(b.x - a.x)) * 180 / .pi
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Two bones from `a` reaching for `b`; `side` 1 bends to the left of that line.
    static func reach(_ a: CGPoint, _ b: CGPoint, _ l1: Double, _ l2: Double, side: Double) -> (CGPoint, CGPoint) {
        let full = max(distance(a, b), 0.000001)
        let d = min(max(full, abs(l1 - l2) + 0.01), l1 + l2 - 0.001)
        let cosine = (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)
        let toward = angle(a, b)
        let bend = acos(min(1, max(-1, cosine))) * 180 / .pi
        return (polar(a, toward + side * bend, l1), polar(a, toward, d))
    }

    init(_ p: MovePose, front: Bool) {
        hip = p.pair("hip") ?? .zero
        let t = p.number("t") ?? 90
        if front { solveFront(p, t) } else { solveSide(p, t) }
    }

    private mutating func solveFront(_ p: MovePose, _ t: Double) {
        func mirror(_ q: CGPoint) -> CGPoint { CGPoint(x: -q.x, y: q.y) }
        let chest = Self.polar(hip, t, p.number("tl") ?? Self.torso)
        let tilt = p.number("sa") ?? 0, half = p.number("sw") ?? 0.19
        shoulder = chest
        shoulderA = Self.polar(chest, tilt, half)
        shoulderB = Self.polar(chest, tilt + 180, half)
        hipA = CGPoint(x: hip.x + 0.1, y: hip.y)
        hipB = CGPoint(x: hip.x - 0.1, y: hip.y)
        elbow = p.pair("e") ?? shoulderA
        hand = p.pair("h") ?? elbow
        elbow2 = p.pair("e2") ?? mirror(elbow)
        hand2 = p.pair("h2") ?? mirror(hand)
        knee = p.pair("k") ?? hipA
        foot = p.pair("f") ?? knee
        knee2 = p.pair("k2") ?? mirror(knee)
        foot2 = p.pair("f2") ?? mirror(foot)
        head = Self.polar(chest, p.number("hda") ?? t, p.number("hl") ?? 0.23)
    }

    private mutating func solveSide(_ p: MovePose, _ t: Double) {
        shoulder = Self.polar(hip, t, Self.torso)
        head = Self.polar(shoulder, p.number("ha") ?? (t + (p.number("hd") ?? 0)), 0.23)

        let pelvis = hip, neck = shoulder
        func leg(_ angles: CGPoint?, _ foot: CGPoint?) -> (CGPoint, CGPoint) {
            if let angles {
                let k = Self.polar(pelvis, Double(angles.x), Self.thigh)
                return (k, Self.polar(k, Double(angles.y), Self.shin))
            }
            return Self.reach(pelvis, foot ?? CGPoint(x: pelvis.x, y: 0.06), Self.thigh, Self.shin, side: 1)
        }
        func arm(_ angles: CGPoint?, _ hand: CGPoint?, _ elbow: CGPoint?) -> (CGPoint, CGPoint) {
            if let elbow, let hand { return (elbow, hand) }
            if let hand { return Self.reach(neck, hand, Self.upperArm, Self.forearm, side: -1) }
            let q = Self.polar(neck, Double(angles?.x ?? -90), Self.upperArm)
            return (q, Self.polar(q, Double(angles?.y ?? -90), Self.forearm))
        }
        func toes(_ knee: CGPoint, _ foot: CGPoint, _ angles: CGPoint?, _ set: Double?) -> Double {
            if let set { return set }
            return angles == nil ? 0 : Self.angle(knee, foot) + 90
        }

        let l = p.pair("l"), f = p.pair("f"), farF = p.pair("f2")
        let farL = p.pair("l2") ?? (farF == nil ? l : nil)
        (knee, foot) = leg(l, f)
        (knee2, foot2) = leg(farL, farF ?? f)
        (elbow, hand) = arm(p.pair("a"), p.pair("h"), p.pair("e"))
        if p.pair("a2") != nil || p.pair("h2") != nil {
            (elbow2, hand2) = arm(p.pair("a2"), p.pair("h2"), p.pair("e2"))
        } else {
            (elbow2, hand2) = (elbow, hand)
        }
        let ownFar = farF != nil || p.pair("l2") != nil
        toe = toes(knee, foot, l, p.number("toe"))
        toe2 = toes(knee2, foot2, farL, p.number("toe2") ?? (ownFar ? nil : p.number("toe")))
    }
}

/// Every figure, and which one goes with an exercise name.
enum MoveLibrary {
    static let all: [MoveFigure] = load()
    static let groups = ["Kettlebell", "Bodyweight", "Chest", "Back", "Legs", "Shoulders", "Arms", "Core"]

    private static let byName: [String: MoveFigure] = Dictionary(all.map { (key($0.name), $0) }, uniquingKeysWith: { a, _ in a })

    /// How much room each figure needs over its whole move, so it doesn't jump around while it's drawn.
    static let bounds: [String: CGRect] = Dictionary(all.map { ($0.name, room(for: $0)) }, uniquingKeysWith: { a, _ in a })

    private static func room(for move: MoveFigure) -> CGRect {
        var minX = 9.0, maxX = -9.0, maxY = 0.0
        let hold = move.hold ?? ""
        let handRoom = hold.contains("bb") || hold.contains("kb") ? 0.22 : 0.1
        for step in 0..<48 {
            let pose = move.pose(at: move.duration * Double(step) / 48)
            let j = MoveJoints(pose, front: move.front == true)
            let shift = move.follow == true ? Double(j.hip.x) : 0
            func include(_ p: CGPoint, _ r: Double) {
                minX = min(minX, Double(p.x) - shift - r)
                maxX = max(maxX, Double(p.x) - shift + r)
                maxY = max(maxY, Double(p.y) + r)
            }
            for p in [j.hip, j.shoulder, j.knee, j.knee2, j.foot, j.foot2, j.elbow, j.elbow2] { include(p, 0.1) }
            include(j.head, 0.13)
            include(j.hand, handRoom)
            include(j.hand2, hold.contains("kb") ? 0.22 : 0.1)
        }
        if let c = move.cable, c.count == 2 {
            maxX = max(maxX, c[0] + 0.12)
            maxY = max(maxY, c[1] + 0.06)
        }
        if let c = move.cables, c.count == 2 {
            minX = -c[0] - 0.1
            maxX = c[0] + 0.1
        }
        if move.gear == "barS" { minX = min(minX, -0.55) }
        if move.bench == "thrust" { minX = min(minX, -1.0) }
        return CGRect(x: minX, y: 0, width: maxX - minX, height: maxY)
    }

    private static func load(bundle: Bundle = .main) -> [MoveFigure] {
        guard let url = bundle.url(forResource: "moves", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([MoveFigure].self, from: data)) ?? []
    }

    /// Lowercase, straight apostrophes, no hyphens, no plural s on the last word.
    static func key(_ name: String) -> String {
        var n = name.lowercased().trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "-", with: " ")
        if n.hasSuffix("s"), !n.hasSuffix("ss") { n.removeLast() }
        return n
    }

    private static let aliases: [String: String] = [
        "ohp": "Overhead press", "military press": "Overhead press", "shoulder press": "Dumbbell shoulder press",
        "rdl": "Romanian deadlift", "back squat": "Squat", "barbell squat": "Squat", "barbell bench press": "Bench press",
        "chest press": "Bench press", "flat bench press": "Bench press", "cable row": "Seated cable row", "seated row": "Seated cable row",
        "dumbbell row": "One-arm dumbbell row", "bent over row": "Barbell row", "curl": "Bicep curl", "dumbbell curl": "Bicep curl",
        "barbell curl": "Bicep curl", "tricep extension": "Overhead tricep extension", "triceps pushdown": "Tricep pushdown",
        "lunge": "Walking lunge", "split squat": "Bulgarian split squat", "hamstring curl": "Leg curl", "swing": "Kettlebell swing",
        "farmer's walk": "Farmer's carry", "farmer carry": "Farmer's carry", "bodyweight squat": "Air squat", "leg raise": "Hanging leg raise",
        "chest fly": "Cable fly", "lat raise": "Lateral raise", "reverse fly": "Rear delt fly", "calf raises": "Calf raise"
    ]

    /// The figure for an exercise: the same name, a common other name, or the longest figure name it contains.
    static func match(_ exercise: String) -> MoveFigure? {
        let n = key(exercise)
        if let same = byName[n] { return same }
        if let alias = aliases.first(where: { key($0.key) == n })?.value { return byName[key(alias)] }
        return all.filter { n.contains(key($0.name)) }.max { $0.name.count < $1.name.count }
    }
}
