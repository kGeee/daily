import SwiftUI

/// A figure doing an exercise over and over. Stands still with Reduce Motion on, or with a fixed `pose` time.
struct MoveFigureView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let move: MoveFigure
    var isMoving = true
    var speed: Double = 1
    /// 0 to 1 through one rep; overrides the loop (the figure follows your finger on the workout screen).
    var rep: Double? = nil
    /// Room left around the figure, as a share of the smaller side.
    var inset: Double = 0.08
    /// Drawn light, for a page or card filled with `Palette.spotGym`.
    var onColor = false
    /// The strip of floor it stands on. Left out on color.
    var hasFloor = true

    private var ink: MoveInk {
        var ink = onColor ? MoveInk.onColor : MoveInk.paper
        if !hasFloor { ink.floor = nil }
        return ink
    }

    var body: some View {
        Group {
            if let rep {
                Canvas { context, size in
                    MovePainter.draw(move, time: rep * move.duration, in: &context, size: size, inset: inset, ink: ink)
                }
            } else if isMoving && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    Canvas { context, size in
                        let time = timeline.date.timeIntervalSinceReferenceDate * speed
                        MovePainter.draw(move, time: time, in: &context, size: size, inset: inset, ink: ink)
                    }
                }
            } else {
                Canvas { context, size in
                    MovePainter.draw(move, time: move.stillTime, in: &context, size: size, inset: inset, ink: ink)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Figure doing \(move.name.lowercased())")
    }
}

/// The colors a figure is drawn in.
private struct MoveInk {
    var figure: Color
    var figureNear: Color
    var figureFar: Color
    var gear: Color
    var gearMid: Color
    var gearSoft: Color
    /// Nil leaves the floor out.
    var floor: Color?
    var floorDeep: Color
    /// The page behind the figure, when the colors are see-through.
    var page: Color?

    static let paper = MoveInk(figure: Palette.figure, figureNear: Palette.figureNear, figureFar: Palette.figureFar,
                               gear: Palette.gear, gearMid: Palette.gearMid, gearSoft: Palette.gearSoft,
                               floor: Palette.floor, floorDeep: Palette.floorDeep, page: nil)

    static let onColor = MoveInk(figure: Palette.heroOn, figureNear: Palette.heroOn.opacity(0.86),
                                 figureFar: Palette.heroOn.opacity(0.6), gear: Palette.scrim.opacity(0.72),
                                 gearMid: Palette.scrim.opacity(0.6), gearSoft: Palette.scrim.opacity(0.42),
                                 floor: nil, floorDeep: Palette.scrim.opacity(0.3), page: Palette.spotGym)
}

/// Draws in meters with the floor at 0 and up as positive, onto a canvas.
private struct MovePen {
    var context: GraphicsContext
    /// Points per meter.
    let scale: Double
    /// Where x = 0 and the floor are on the canvas.
    let origin: CGPoint
    let ink: MoveInk

    /// See-through colors go over the page's own color first, so limbs that cross stay solid.
    func fill(_ path: Path, _ color: Color) {
        if let page = ink.page { context.fill(path, with: .color(page)) }
        context.fill(path, with: .color(color))
    }

    func stroke(_ path: Path, _ color: Color, _ style: StrokeStyle) {
        if let page = ink.page { context.stroke(path, with: .color(page), style: style) }
        context.stroke(path, with: .color(color), style: style)
    }

    func place(_ p: CGPoint) -> CGPoint {
        CGPoint(x: Double(origin.x) + Double(p.x) * scale, y: Double(origin.y) - Double(p.y) * scale)
    }

    func disc(_ center: CGPoint, _ radius: Double, _ color: Color) {
        ellipse(center, radius, radius, color)
    }

    func ellipse(_ center: CGPoint, _ rx: Double, _ ry: Double, _ color: Color, turn: Double = 0) {
        let rect = CGRect(x: -rx * scale, y: -ry * scale, width: 2 * rx * scale, height: 2 * ry * scale)
        fill(Path(ellipseIn: rect).applying(spot(center, turn)), color)
    }

    /// A rounded bar centered on a point, turned counterclockwise.
    func block(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double, _ color: Color, turn: Double = 0) {
        let rect = CGRect(x: -width / 2 * scale, y: -height / 2 * scale, width: width * scale, height: height * scale)
        let path = Path(roundedRect: rect, cornerRadius: radius * scale)
        fill(path.applying(spot(CGPoint(x: x, y: y), turn)), color)
    }

    func line(_ a: CGPoint, _ b: CGPoint, _ width: Double, _ color: Color) {
        var path = Path()
        path.move(to: place(a))
        path.addLine(to: place(b))
        stroke(path, color, StrokeStyle(lineWidth: width * scale, lineCap: .round))
    }

    /// Two circles and the skin between them: every arm and leg is one of these.
    func limb(_ a: CGPoint, _ b: CGPoint, _ r1: Double, _ r2: Double, _ color: Color) {
        let d = max(MoveJoints.distance(a, b), 0.0001)
        let toward = atan2(Double(b.y - a.y), Double(b.x - a.x))
        let open = acos(min(1, max(-1, (r1 - r2) / d)))
        var points: [CGPoint] = []
        let steps = 10
        let sweep: Double = 2 * Double.pi - 2 * open
        for i in 0...steps {
            let g: Double = toward + open + sweep * Double(i) / Double(steps)
            points.append(place(CGPoint(x: Double(a.x) + r1 * cos(g), y: Double(a.y) + r1 * sin(g))))
        }
        for i in 0...steps {
            let g: Double = toward - open + 2 * open * Double(i) / Double(steps)
            points.append(place(CGPoint(x: Double(b.x) + r2 * cos(g), y: Double(b.y) + r2 * sin(g))))
        }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        fill(path, color)
    }

    /// The bell hangs from the hand in the direction `angle`.
    func kettlebell(_ hand: CGPoint, _ angle: Double) {
        let turn = spot(hand, angle + 90)
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * scale, y: -y * scale) }
        var handle = Path()
        handle.move(to: at(-0.075, -0.12))
        handle.addQuadCurve(to: at(-0.04, 0.012), control: at(-0.08, 0.012))
        handle.addLine(to: at(0.04, 0.012))
        handle.addQuadCurve(to: at(0.075, -0.12), control: at(0.08, 0.012))
        stroke(handle.applying(turn), ink.gearSoft,
               StrokeStyle(lineWidth: 0.032 * scale, lineCap: .round, lineJoin: .round))
        let ball = CGRect(x: -0.108 * scale, y: (0.17 - 0.108) * scale, width: 0.216 * scale, height: 0.216 * scale)
        fill(Path(ellipseIn: ball).applying(turn), ink.gear)
        let base = CGRect(x: -0.06 * scale, y: 0.235 * scale, width: 0.12 * scale, height: 0.05 * scale)
        fill(Path(base).applying(turn), ink.gear)
    }

    /// Moves a shape drawn around zero (y down) to a point, turned counterclockwise.
    private func spot(_ p: CGPoint, _ degrees: Double) -> CGAffineTransform {
        let q = place(p)
        return CGAffineTransform(translationX: q.x, y: q.y).rotated(by: CGFloat(-degrees * .pi / 180))
    }
}

private enum MovePainter {
    static func draw(_ move: MoveFigure, time: Double, in context: inout GraphicsContext, size: CGSize, inset: Double, ink: MoveInk) {
        guard size.width > 4, size.height > 4 else { return }
        let room = MoveLibrary.bounds[move.name] ?? CGRect(x: -0.6, y: 0, width: 1.2, height: 2)
        let pose = move.pose(at: time)
        let front = move.front == true
        let j = MoveJoints(pose, front: front)
        let w = Double(size.width), h = Double(size.height)
        let usable: Double = 1 - inset * 2
        let acrossScale: Double = w * usable / Double(room.width)
        let upScale: Double = h * usable / (Double(room.height) + 0.05)
        let scale = min(acrossScale, upScale)
        let shift = move.follow == true ? Double(j.hip.x) : 0
        let floorY = h - h * inset - scale * 0.03
        let middle = w / 2 - scale * Double(room.midX)

        if let floorColor = ink.floor {
            let floor = CGRect(x: 0, y: floorY, width: w, height: max(h - floorY, 0))
            context.fill(Path(floor), with: .color(floorColor))
        }
        if move.follow == true {
            // Marks on the floor slide back as it walks.
            var x = -shift.truncatingRemainder(dividingBy: 0.4) - 4
            while x < 4 {
                let mark = CGRect(x: middle + x * scale, y: floorY + 0.04 * scale, width: 0.16 * scale, height: 0.02 * scale)
                context.fill(Path(mark), with: .color(ink.floorDeep))
                x += 0.4
            }
        }

        let pen = MovePen(context: context, scale: scale, origin: CGPoint(x: middle - shift * scale, y: floorY), ink: ink)
        let xs = [j.hip.x, j.foot.x, j.foot2.x, j.shoulder.x].map { Double($0) }
        let left = xs.min() ?? 0, right = xs.max() ?? 0
        pen.ellipse(CGPoint(x: (left + right) / 2, y: -0.012), (right - left) / 2 + 0.2, 0.02, Palette.scrim.opacity(0.18))
        gearBehind(pen, move, j)
        if front { drawFront(pen, move, pose, j) } else { drawSide(pen, move, pose, j) }
        gearInFront(pen, move, j)
    }

    // MARK: The body

    private static func drawFront(_ pen: MovePen, _ move: MoveFigure, _ pose: MovePose, _ j: MoveJoints) {
        let hold = move.hold ?? ""
        let sides = [(j.shoulderA, j.elbow, j.hand), (j.shoulderB, j.elbow2, j.hand2)]
        let behind = hold == "kbH" && (pose.number("bk") ?? 0) > 0.5
        let bell = CGPoint(x: (j.hand.x + j.hand2.x) / 2, y: (j.hand.y + j.hand2.y) / 2)
        if behind {
            pen.kettlebell(bell, pose.number("ka") ?? -90)
            for (s, e, h) in sides { arm(pen, s, e, h, pen.ink.figureFar) }
        }
        for (top, knee, foot) in [(j.hipA, j.knee, j.foot), (j.hipB, j.knee2, j.foot2)] {
            let out = foot.x < j.hip.x ? -0.05 : 0.05
            pen.limb(foot, CGPoint(x: Double(foot.x) + out, y: Double(foot.y) - 0.035), 0.045, 0.035, pen.ink.figureNear)
            pen.limb(top, knee, 0.092, 0.062, pen.ink.figure)
            pen.limb(knee, foot, 0.06, 0.042, pen.ink.figure)
        }
        if hold == "kbW" { arm(pen, j.shoulderB, j.elbow2, j.hand2, pen.ink.figureFar) }

        var torso = Path()
        torso.addLines([j.hipB, j.hipA, j.shoulderA, j.shoulderB].map { pen.place($0) })
        torso.closeSubpath()
        pen.fill(torso, pen.ink.figure)
        pen.stroke(torso, pen.ink.figure, StrokeStyle(lineWidth: 0.13 * pen.scale, lineJoin: .round))
        pen.limb(j.shoulder, j.head, 0.055, 0.05, pen.ink.figureNear)
        pen.ellipse(j.head, 0.1, 0.122, pen.ink.figure)

        if hold == "kbW" {
            arm(pen, j.shoulderA, j.elbow, j.hand, pen.ink.figureNear)
            pen.kettlebell(j.hand, -110)
        } else if !behind {
            if hold == "kbH" { pen.kettlebell(bell, pose.number("ka") ?? -90) }
            for (s, e, h) in sides {
                if !hold.isEmpty && hold != "kbH" { held(pen, hold, h, e, isFar: false, pose) }
                arm(pen, s, e, h, pen.ink.figureNear)
            }
        }
    }

    private static func arm(_ pen: MovePen, _ shoulder: CGPoint, _ elbow: CGPoint, _ hand: CGPoint, _ color: Color) {
        pen.limb(shoulder, elbow, 0.066, 0.05, color)
        pen.limb(elbow, hand, 0.05, 0.036, color)
        pen.disc(hand, 0.045, color)
    }

    private static func drawSide(_ pen: MovePen, _ move: MoveFigure, _ pose: MovePose, _ j: MoveJoints) {
        let hold = move.hold ?? ""
        let t = pose.number("t") ?? 90
        let ownFar = ["f2", "l2", "h2", "a2"].contains { pose.values[$0] != nil }
        let ownFarLeg = pose.values["f2"] != nil || pose.values["l2"] != nil
        // The far side peeks out a little when it does the same as the near side.
        func peek(_ p: CGPoint) -> CGPoint { ownFar ? p : CGPoint(x: p.x + 0.035, y: p.y + 0.006) }

        let oneInTheMiddle = ["han", "bb", "bbBack", "bbFront", "bbHip", "ez", "db1", "gob"].contains(hold)
        if !hold.isEmpty, move.near != true, !oneInTheMiddle {
            held(pen, hold, peek(j.hand2), peek(j.elbow2), isFar: move.far != true, pose)
        }
        pen.limb(j.shoulder, peek(j.elbow2), 0.066, 0.05, pen.ink.figureFar)
        pen.limb(peek(j.elbow2), peek(j.hand2), 0.05, 0.036, pen.ink.figureFar)
        pen.disc(peek(j.hand2), 0.042, pen.ink.figureFar)
        let knee2 = ownFarLeg ? j.knee2 : peek(j.knee2)
        let foot2 = ownFarLeg ? j.foot2 : CGPoint(x: j.foot2.x + 0.035, y: j.foot2.y)
        shoe(pen, foot2, j.toe2, pose, pen.ink.figureFar)
        pen.limb(j.hip, knee2, 0.095, 0.062, pen.ink.figureFar)
        pen.limb(knee2, foot2, 0.062, 0.044, pen.ink.figureFar)

        shoe(pen, j.foot, j.toe, pose, pen.ink.figureNear)
        pen.limb(j.hip, j.knee, 0.098, 0.064, pen.ink.figure)
        pen.limb(j.knee, j.foot, 0.064, 0.045, pen.ink.figure)
        let curve = pose.number("cv") ?? 0
        if curve > 0.001 {
            let half = CGPoint(x: (j.hip.x + j.shoulder.x) / 2, y: (j.hip.y + j.shoulder.y) / 2)
            let back = MoveJoints.polar(half, t + 90, curve)
            pen.limb(j.hip, back, 0.118, 0.13, pen.ink.figure)
            pen.limb(back, j.shoulder, 0.13, 0.105, pen.ink.figure)
        } else {
            let chest = MoveJoints.polar(j.hip, t, 0.4)
            pen.limb(j.hip, chest, 0.115, 0.136, pen.ink.figure)
            pen.limb(chest, j.shoulder, 0.136, 0.1, pen.ink.figure)
        }
        pen.limb(j.shoulder, j.head, 0.056, 0.05, pen.ink.figureNear)
        let tilt = pose.number("ha") ?? (t + (pose.number("hd") ?? 0))
        pen.ellipse(j.head, 0.102, 0.124, pen.ink.figure, turn: tilt - 90)

        switch hold {
        case "bbBack": plate(pen, MoveJoints.polar(MoveJoints.polar(j.shoulder, t + 90, 0.1), t, 0.03))
        case "bbFront": plate(pen, MoveJoints.polar(MoveJoints.polar(j.shoulder, t - 90, 0.11), t, 0.05))
        case "bbHip": plate(pen, CGPoint(x: j.hip.x, y: j.hip.y + 0.15))
        case "": break
        default:
            if move.far != true { held(pen, hold, j.hand, j.elbow, isFar: false, pose) }
        }
        pen.limb(j.shoulder, j.elbow, 0.07, 0.053, pen.ink.figureNear)
        pen.limb(j.elbow, j.hand, 0.053, 0.038, pen.ink.figureNear)
        pen.disc(j.hand, 0.046, pen.ink.figureNear)
    }

    private static func shoe(_ pen: MovePen, _ foot: CGPoint, _ toe: Double, _ pose: MovePose, _ color: Color) {
        let tip = MoveJoints.polar(foot, toe, pose.number("tl") ?? 0.17)
        let heel = MoveJoints.polar(MoveJoints.polar(foot, toe + 180, 0.02), toe - 90, 0.0175)
        pen.limb(heel, MoveJoints.polar(tip, toe - 90, 0.028), 0.044, 0.03, color)
    }

    // MARK: What it holds

    private static func plate(_ pen: MovePen, _ p: CGPoint, _ size: Double = 0.215) {
        pen.disc(p, size, pen.ink.gear)
        pen.disc(p, size * 0.7, pen.ink.gearMid)
        pen.disc(p, 0.035, pen.ink.gearSoft)
    }

    private static func held(_ pen: MovePen, _ hold: String, _ hand: CGPoint, _ elbow: CGPoint, isFar: Bool, _ pose: MovePose) {
        let g = MoveJoints.angle(elbow, hand)
        let metal = isFar ? pen.ink.gearSoft : pen.ink.gear
        func ends(_ a: CGPoint, _ b: CGPoint, _ width: Double, _ height: Double, turn: Double, _ color: Color) {
            pen.line(a, b, 0.032, pen.ink.gearSoft)
            for q in [a, b] { pen.block(Double(q.x), Double(q.y), width, height, 0.022, color, turn: turn) }
        }
        switch hold {
        case "bb":
            if !isFar { plate(pen, hand) }
        case "ez":
            if !isFar { plate(pen, hand, 0.125) }
        case "db":
            pen.disc(hand, 0.075, metal)
            if !isFar { pen.disc(hand, 0.03, pen.ink.gearSoft) }
        case "dbh":
            ends(MoveJoints.polar(hand, g + 90, 0.1), MoveJoints.polar(hand, g - 90, 0.1), 0.075, 0.13, turn: g + 90, metal)
        case "db1":
            if !isFar { ends(MoveJoints.polar(hand, g + 180, 0.16), MoveJoints.polar(hand, g, 0.02), 0.08, 0.17, turn: g, metal) }
        case "gob":
            if !isFar {
                ends(CGPoint(x: hand.x, y: hand.y + 0.06), CGPoint(x: hand.x, y: hand.y - 0.16), 0.17, 0.07, turn: 0, metal)
            }
        case "dbf":
            let long = abs(Double(hand.x - elbow.x)) > 0.12 ? 0.09 : 0.05
            ends(CGPoint(x: Double(hand.x), y: Double(hand.y) - long), CGPoint(x: Double(hand.x), y: Double(hand.y) + long),
                 0.12, 0.065, turn: 0, metal)
        case "han":
            if !isFar { pen.disc(hand, 0.035, pen.ink.gear) }
        case "kb":
            pen.kettlebell(hand, pose.number("ka") ?? -90)
        case "kb2":
            if !isFar { pen.kettlebell(hand, pose.number("ka") ?? -90) }
        default:
            break
        }
    }

    // MARK: Benches and machines

    private static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private static func gearBehind(_ pen: MovePen, _ move: MoveFigure, _ j: MoveJoints) {
        bench(pen, move.bench ?? "")
        machine(pen, move, j)
        if let c = move.cable, c.count == 2 {
            let top = pt(c[0], c[1])
            pen.line(pt(c[0] + 0.1, 0), pt(c[0] + 0.1, c[1] + 0.04), 0.045, pen.ink.floorDeep)
            pen.line(top, j.hand, 0.014, pen.ink.gearSoft)
            pen.disc(top, 0.055, pen.ink.gear)
            pen.disc(top, 0.02, pen.ink.floorDeep)
        }
        if let c = move.cables, c.count == 2 {
            for (side, hand) in [(1.0, j.hand), (-1.0, j.hand2)] {
                let top = pt(side * c[0], c[1])
                pen.line(pt(side * c[0], 0), pt(side * c[0], c[1] + 0.1), 0.05, pen.ink.floorDeep)
                pen.line(top, hand, 0.014, pen.ink.gearSoft)
                pen.disc(top, 0.055, pen.ink.gear)
            }
        }
    }

    private static func bench(_ pen: MovePen, _ name: String) {
        let g = pen.ink.gear
        func post(_ x: Double, _ y0: Double, _ y1: Double) { pen.line(pt(x, y0), pt(x, y1), 0.035, pen.ink.gearSoft) }
        switch name {
        case "flat":
            pen.block(-0.28, 0.38, 1.12, 0.07, 0.03, g)
            post(-0.62, 0.03, 0.35)
            post(0.1, 0.03, 0.35)
        case "inc":
            pen.line(pt(-0.05, 0.4), pt(-0.64, 0.94), 0.07, g)
            pen.line(pt(-0.02, 0.38), pt(0.24, 0.38), 0.07, g)
            post(-0.34, 0.03, 0.62)
            post(0.12, 0.03, 0.36)
        case "up":
            pen.line(pt(-0.16, 0.42), pt(-0.18, 1.12), 0.06, g)
            pen.line(pt(-0.14, 0.4), pt(0.22, 0.4), 0.07, g)
            post(-0.05, 0.03, 0.37)
        case "seat":
            pen.line(pt(-0.12, 0.4), pt(0.16, 0.4), 0.07, g)
            post(0.02, 0.03, 0.37)
        case "low":
            pen.line(pt(-0.34, 0.24), pt(0.12, 0.24), 0.06, g)
            post(-0.3, 0.03, 0.22)
            post(0, 0.03, 0.22)
        case "row":
            pen.line(pt(-0.55, 0.4), pt(0.62, 0.4), 0.07, g)
            post(-0.4, 0.03, 0.37)
            post(0.5, 0.03, 0.37)
        case "thrust":
            pen.block(-0.66, 0.4, 0.4, 0.09, 0.03, g)
            post(-0.8, 0.03, 0.36)
            post(-0.54, 0.03, 0.36)
        case "rear":
            pen.block(-0.78, 0.39, 0.42, 0.08, 0.03, g)
            post(-0.92, 0.03, 0.36)
            post(-0.64, 0.03, 0.36)
        case "lp":
            pen.line(pt(-0.52, 0.4), pt(-0.8, 0.92), 0.07, g)
            pen.line(pt(-0.52, 0.35), pt(-0.2, 0.33), 0.07, g)
            post(-0.4, 0.03, 0.33)
        case "chair":
            pen.line(pt(-0.36, 0.46), pt(-0.44, 1.02), 0.06, g)
            pen.line(pt(-0.34, 0.44), pt(0.14, 0.44), 0.07, g)
            post(-0.1, 0.03, 0.41)
        case "prone":
            pen.line(pt(-0.42, 0.48), pt(0.72, 0.48), 0.07, g)
            post(-0.25, 0.03, 0.45)
            post(0.5, 0.03, 0.45)
        case "seatF":
            pen.block(0, 0.4, 0.46, 0.08, 0.03, g)
            post(-0.12, 0.03, 0.37)
            post(0.12, 0.03, 0.37)
        default:
            break
        }
    }

    private static func machine(_ pen: MovePen, _ move: MoveFigure, _ j: MoveJoints) {
        let g = pen.ink.gear, soft = pen.ink.gearSoft, frame = pen.ink.floorDeep
        let grip = move.start.pair("h") ?? .zero
        switch move.gear ?? "" {
        case "barI":
            pen.line(CGPoint(x: grip.x, y: 0), grip, 0.03, frame)
        case "barS":
            pen.line(pt(-0.5, 0), pt(-0.5, Double(grip.y)), 0.045, frame)
            pen.line(pt(-0.5, Double(grip.y)), grip, 0.04, frame)
        case "bar":
            pen.line(pt(-0.62, 0), pt(-0.62, 2.25), 0.035, frame)
            pen.line(pt(0.62, 0), pt(0.62, 2.25), 0.035, frame)
            pen.line(pt(-0.68, 2.25), pt(0.68, 2.25), 0.04, g)
        case "dip":
            pen.line(pt(-0.35, 0.97), pt(0.4, 0.97), 0.04, g)
            pen.line(pt(-0.2, 0.03), pt(-0.2, 0.95), 0.035, soft)
            pen.line(pt(0.3, 0.03), pt(0.3, 0.95), 0.035, soft)
        case "preach":
            let a = MoveJoints.polar(j.shoulder, -62, 0.12), b = MoveJoints.polar(j.shoulder, -53, 0.5)
            pen.line(CGPoint(x: a.x + 0.02, y: a.y - 0.05), CGPoint(x: b.x + 0.02, y: b.y - 0.07), 0.08, g)
            pen.line(pt(0.16, 0.03), pt(0.16, 0.72), 0.04, soft)
            pen.line(pt(-0.3, 0.43), pt(0, 0.43), 0.07, g)
            pen.line(pt(-0.15, 0.03), pt(-0.15, 0.4), 0.035, soft)
        case "pec":
            pen.line(pt(0, 0.1), pt(0, 1.6), 0.3, frame)
            pen.block(0, 0.42, 0.42, 0.08, 0.03, g)
        case "foot":
            pen.line(pt(0.84, 0.1), pt(0.8, 0.52), 0.05, g)
        case "legp":
            let f = j.foot
            pen.line(CGPoint(x: f.x + 0.06, y: f.y - 0.16), CGPoint(x: f.x, y: f.y + 0.3), 0.06, g)
            pen.line(CGPoint(x: f.x + 0.06, y: f.y + 0.05), pt(1.0, 0.74), 0.045, soft)
            pen.line(pt(1.0, 0.02), pt(1.0, 1.1), 0.05, frame)
        default:
            break
        }
    }

    private static func gearInFront(_ pen: MovePen, _ move: MoveFigure, _ j: MoveJoints) {
        let shin = MoveJoints.angle(j.knee, j.foot)
        switch move.gear ?? "" {
        case "barS", "barI":
            pen.disc(move.start.pair("h") ?? .zero, 0.038, pen.ink.gear)
        case "pad":
            pen.block(0.24, 0.68, 0.16, 0.09, 0.04, pen.ink.gear)
        case "ext":
            pen.disc(MoveJoints.polar(MoveJoints.polar(j.knee, shin, 0.37), shin + 90, 0.1), 0.05, pen.ink.gear)
        case "curl":
            pen.disc(MoveJoints.polar(MoveJoints.polar(j.knee, shin, 0.37), shin - 90, 0.1), 0.05, pen.ink.gear)
        case "pec":
            for (e, h) in [(j.elbow, j.hand), (j.elbow2, j.hand2)] {
                pen.line(CGPoint(x: e.x, y: e.y + 0.02), CGPoint(x: h.x, y: h.y - 0.06), 0.05, pen.ink.gear)
            }
        default:
            break
        }
    }
}

/// A figure on a rounded card, for lists and tiles.
struct MoveTile: View {
    let exercise: String
    var size: CGFloat = 56
    var isMoving = true
    /// On a soft orange square with no floor.
    var onTint = false

    var body: some View {
        if let move = MoveLibrary.match(exercise) {
            MoveFigureView(move: move, isMoving: isMoving, inset: 0.05, hasFloor: !onTint)
                .frame(width: size, height: size)
                .background(onTint ? Palette.gymTint : Palette.card2)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        } else {
            Image(systemName: LoadKind.of(exercise).symbol)
                .font(.daily(size: size * 0.38, weight: .semibold))
                .foregroundStyle(Palette.gym)
                .frame(width: size, height: size)
                .background(Palette.gymTint, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        }
    }
}
