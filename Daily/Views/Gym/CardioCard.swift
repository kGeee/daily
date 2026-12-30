import SwiftUI
import SwiftData

/// Cardio in a workout: the treadmill with its speed and angle, or minutes on another machine.
struct CardioCard: View {
    @Bindable var session: WorkoutSession
    /// Called after a change, so the Lock Screen card and calories keep up.
    var onChange: () -> Void = {}

    private var kind: CardioKind? { CardioKind(rawValue: session.cardioKindRaw) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(text: "Cardio")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CardioKind.allCases) { option in
                        ChoiceChip(title: option.title, isOn: kind == option, tint: Palette.gym) { pick(option) }
                    }
                }
            }
            if let kind {
                if kind.isTreadmill {
                    TreadmillPanel(session: session, kind: kind, onChange: onChange)
                } else {
                    machine(kind)
                }
            }
        }
        .card()
    }

    private func pick(_ option: CardioKind) {
        let now = Date()
        let isOff = kind == option
        // Leaving the treadmill stops it.
        if session.treadmill.isRunning, isOff || !option.isTreadmill {
            session.editTreadmill(at: now) { $0.stop(at: now) }
        }
        session.cardioKindRaw = isOff ? "" : option.rawValue
        if !isOff, option.isTreadmill, !session.treadmill.isRunning, session.treadmill.stages.isEmpty {
            session.editTreadmill(at: now) { log in
                log.mph = option == .run ? 6 : 3
                log.incline = option == .run ? 1 : 10
            }
        }
        onChange()
    }

    private func machine(_ kind: CardioKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper(value: $session.cardioMinutes, in: 0...240, step: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.cardioMinutes == 0 ? "None yet" : "\(session.cardioMinutes) min")
                        .font(.daily(.title3).weight(.heavy))
                        .foregroundStyle(Palette.ink)
                    if session.cardioMinutes > 0 {
                        Text("\(Int(Burn.cardio(for: session).rounded())) cal")
                            .font(.daily(.subheadline).weight(.bold))
                            .foregroundStyle(Palette.gymText)
                    }
                }
            }
            .onChange(of: session.cardioMinutes) { onChange() }
            TextField("Notes, like level 8", text: $session.cardioNote)
                .font(.daily(.subheadline))
                .padding(12)
                .background(Palette.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// The treadmill: drag the belt to the angle, set the speed, and start it.
struct TreadmillPanel: View {
    @Bindable var session: WorkoutSession
    let kind: CardioKind
    var onChange: () -> Void = {}

    /// Dial positions while a finger is on them; saved when it lets go.
    @State private var draftIncline: Double?
    @State private var draftSpeed: Double?
    @GestureState private var isTilting = false
    @State private var addMinutes = 10

    private var log: TreadmillLog { session.treadmill }
    private var incline: Double { draftIncline ?? log.incline }
    private var speed: Double { draftSpeed ?? log.mph }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            angle
            speedDial
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                VStack(spacing: 14) {
                    totals(at: timeline.date)
                    if !log.stages.isEmpty { stages }
                }
            }
            HStack(spacing: 10) {
                Button(action: toggleRun) {
                    Label(log.isRunning ? "Stop" : (log.stages.isEmpty ? "Start" : "Go again"),
                          systemImage: log.isRunning ? "stop.fill" : "play.fill")
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Palette.gym, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            if !log.isRunning { alreadyDone }
            Text("Calories come from the speed and incline, and count what you burn on top of resting. A treadmill's own number usually includes resting too, so it reads higher. Holding the rails makes both too high.")
                .font(.daily(.caption))
                .foregroundStyle(Palette.muted)
        }
    }

    // MARK: Angle

    private var angle: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Coach.format(incline) + "%")
                    .font(.daily(size: 34, weight: .heavy).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
                Text("incline, " + String(format: "%.1f°", Treadmill.degrees(incline)))
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.gymText)
                Spacer()
                nudge("minus", label: "Less incline") { save(incline: log.incline - 0.5) }
                nudge("plus", label: "More incline") { save(incline: log.incline + 0.5) }
            }
            TreadmillPicture(incline: incline, mph: speed, isMoving: log.isRunning && !session.isPaused, running: Treadmill.isRunning(mph: speed, kind: kind))
                .frame(height: 190)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .updating($isTilting) { _, tilting, _ in tilting = true }
                        .onChanged { value in
                            let start = log.incline
                            let next = start - Double(value.translation.height) / 9
                            draftIncline = min(max((next * 2).rounded() / 2, 0), max(Treadmill.drawnIncline, start))
                        }
                        .onEnded { _ in
                            if let draftIncline { save(incline: draftIncline) }
                            draftIncline = nil
                        }
                )
                .accessibilityElement()
                .accessibilityLabel("Incline")
                .accessibilityValue(Coach.format(incline) + " percent, " + String(format: "%.1f degrees", Treadmill.degrees(incline)))
                .accessibilityAdjustableAction { direction in
                    save(incline: log.incline + (direction == .increment ? 0.5 : -0.5))
                }
        }
        .onChange(of: isTilting) { _, tilting in
            // A drag the system cancelled doesn't leave an angle that was never saved.
            if !tilting { draftIncline = nil }
        }
        .sensoryFeedback(.selection, trigger: incline)
    }

    private var speedDial: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(format: "%.1f", speed))
                    .font(.daily(size: 34, weight: .heavy).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Text("mph")
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.gymText)
                Spacer()
                nudge("minus", label: "Slower") { save(speed: log.mph - 0.1) }
                nudge("plus", label: "Faster") { save(speed: log.mph + 0.1) }
            }
            Slider(value: Binding(get: { speed }, set: { draftSpeed = Treadmill.snapSpeed($0) }),
                   in: Treadmill.speeds) { editing in
                guard !editing else { return }
                if let draftSpeed { save(speed: draftSpeed) }
                draftSpeed = nil
            }
            .tint(Palette.gym)
            .accessibilityLabel("Speed")
            .accessibilityValue(String(format: "%.1f miles an hour", speed))
        }
    }

    private func nudge(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.daily(size: 17, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .background(Palette.card2, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Numbers

    private func totals(at now: Date) -> some View {
        let seconds = log.seconds(at: now)
        let calories = Int(Burn.cardio(for: session, until: now).rounded())
        return HStack(spacing: 8) {
            number(Pomodoro.clock(seconds.rounded(.down)), "time")
            number(String(format: "%.2f mi", log.miles(at: now)), "distance")
            number("\(Int(log.climb(at: now)).formatted()) ft", "climbed")
            number("\(calories) cal", "burned")
        }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.daily(size: 17, weight: .heavy).monospacedDigit())
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label).font(.daily(.caption)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stages: some View {
        VStack(spacing: 0) {
            ForEach(log.stages) { stage in
                HStack {
                    Text(Pomodoro.clock(stage.seconds))
                        .font(.daily(.subheadline).weight(.bold).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                        .frame(width: 58, alignment: .leading)
                    Text(String(format: "%.1f mph at ", stage.mph) + Coach.format(stage.incline) + "%")
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                    Spacer()
                    Text("\(Int(Treadmill.kcal(stage, kind: kind, bodyLb: Burn.bodyWeightLb).rounded())) cal")
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.gymText)
                    Button {
                        session.editTreadmill { $0.stages.removeAll { $0.id == stage.id } }
                        onChange()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.daily(size: 13, weight: .bold))
                            .foregroundStyle(Palette.muted)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove this stretch")
                }
                if stage.id != log.stages.last?.id { Divider().overlay(Palette.line) }
            }
        }
    }

    /// For a walk you've finished without the timer.
    private var alreadyDone: some View {
        HStack(spacing: 10) {
            Stepper(value: $addMinutes, in: 1...180) {
                Text("Already did \(addMinutes) min")
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.ink)
            }
            Button("Add") {
                session.editTreadmill { $0.add(seconds: Double(addMinutes) * 60, mph: $0.mph, incline: $0.incline) }
                onChange()
            }
            .font(.daily(.subheadline).weight(.bold))
            .foregroundStyle(Palette.gymText)
            .frame(minWidth: 60, minHeight: 44)
            .background(Palette.gymTint, in: Capsule())
            .buttonStyle(.plain)
        }
    }

    // MARK: Changes

    private func toggleRun() {
        let now = Date()
        if session.isPaused { session.resume(at: now) }
        session.editTreadmill(at: now) { log in
            if log.isRunning { log.stop(at: now) } else { log.start(at: now) }
        }
        onChange()
    }

    private func save(incline: Double? = nil, speed: Double? = nil) {
        let now = Date()
        session.editTreadmill(at: now) { log in
            log.setDials(mph: speed ?? log.mph, incline: incline ?? log.incline, at: now)
        }
        onChange()
    }
}

/// A treadmill from the side at its real angle, with a figure walking on it.
struct TreadmillPicture: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let incline: Double
    let mph: Double
    let isMoving: Bool
    let running: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving || reduceMotion)) { timeline in
            Canvas { context, size in
                draw(&context, size, time: isMoving ? timeline.date.timeIntervalSinceReferenceDate : 0)
            }
        }
        .background(Palette.card2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, time: Double) {
        let angle = Treadmill.degrees(incline) * .pi / 180
        let length = min(size.width * 0.62, 250)
        let back = CGPoint(x: size.width * 0.16, y: size.height - 26)
        // Along the belt, and straight out of it.
        func along(_ d: Double, _ up: Double = 0) -> CGPoint {
            let x: Double = Double(back.x) + d * cos(angle) - up * sin(angle)
            let y: Double = Double(back.y) - d * sin(angle) - up * cos(angle)
            return CGPoint(x: x, y: y)
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: Color, dash: [CGFloat] = []) {
            var path = Path()
            path.move(to: a)
            path.addLine(to: b)
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
        }

        let end = Double(length)
        // The floor and the angle between it and the belt.
        line(CGPoint(x: 12, y: back.y + 14), CGPoint(x: size.width - 12, y: back.y + 14), 2, Palette.idle)
        if incline > 0 {
            line(back, CGPoint(x: Double(back.x) + end, y: Double(back.y)), 2, Palette.faint, dash: [2, 6])
            var arc = Path()
            let radius = CGFloat(end * 0.78)
            for step in 0...12 {
                let a = angle * Double(step) / 12
                let x: Double = Double(back.x) + Double(radius) * cos(a)
                let y: Double = Double(back.y) - Double(radius) * sin(a)
                let point = CGPoint(x: x, y: y)
                if step == 0 { arc.move(to: point) } else { arc.addLine(to: point) }
            }
            context.stroke(arc, with: .color(Palette.gym), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        // Frame: a leg under the front, the upright and the console.
        line(along(end - 8), CGPoint(x: along(end - 8).x, y: back.y + 12), 7, Palette.gearSoft)
        line(along(end - 6), along(end + 6, 92), 7, Palette.gearSoft)
        line(along(end + 8, 92), along(end - 22, 84), 9, Palette.gear)
        line(along(-4), along(end + 4), 15, Palette.gear)
        // Marks on the belt run back at your speed.
        let shift = (time * mph * 14).truncatingRemainder(dividingBy: 26)
        var d = end - shift
        while d > 4 {
            line(along(max(d - 9, 2), 7.5), along(min(d, end), 7.5), 2, Palette.gearSoft)
            d -= 26
        }
        walker(&context, feet: along(end * 0.46, 8), time: time)
    }

    /// Two-bone legs, arms swinging against them, leaning a little more the steeper and faster it is.
    private func walker(_ context: inout GraphicsContext, feet: CGPoint, time: Double) {
        let scale = 62.0
        let angle = Treadmill.degrees(incline)
        let cadence = running ? 1.35 : 0.55 + mph * 0.12
        let turn = time * cadence * 2 * .pi
        let stride = running ? 0.34 : min(0.14 + mph * 0.045, 0.3)
        let lean = (running ? 8.0 : 3.0) + angle * 0.6
        func place(_ p: CGPoint) -> CGPoint { CGPoint(x: Double(feet.x) + Double(p.x) * scale, y: Double(feet.y) - Double(p.y) * scale) }

        let bob = abs(sin(turn)) * (running ? 0.05 : 0.015)
        let hip = CGPoint(x: 0, y: (running ? 0.86 : 0.9) + bob)
        let shoulder = MoveJoints.polar(hip, 90 - lean, MoveJoints.torso)
        let head = MoveJoints.polar(shoulder, 90 - lean * 0.5, 0.23)
        let slope = tan(angle * .pi / 180)

        func leg(_ phase: Double, _ color: Color) {
            // On the belt for half the turn, lifted for the other half.
            let x = cos(phase) * stride
            let lift = max(-sin(phase), 0) * (running ? 0.3 : 0.12)
            let foot = CGPoint(x: x, y: 0.05 + x * slope + lift)
            let (knee, ankle) = MoveJoints.reach(hip, foot, MoveJoints.thigh, MoveJoints.shin, side: 1)
            limb(&context, [hip, knee, ankle].map(place), 0.15 * scale, color)
            let toe = MoveJoints.polar(ankle, angle - max(-sin(phase), 0) * 25, 0.15)
            limb(&context, [ankle, toe].map(place), 0.08 * scale, color)
        }
        func arm(_ phase: Double, _ color: Color) {
            let swing = cos(phase) * (running ? 42 : 24)
            let elbow = MoveJoints.polar(shoulder, -90 - lean + swing, MoveJoints.upperArm)
            let hand = MoveJoints.polar(elbow, -90 + swing + (running ? 85 : 30), MoveJoints.forearm)
            limb(&context, [shoulder, elbow, hand].map(place), 0.1 * scale, color)
        }

        arm(turn, Palette.figureFar)
        leg(turn + .pi, Palette.figureFar)
        leg(turn, Palette.figure)
        limb(&context, [hip, shoulder].map(place), 0.25 * scale, Palette.figure)
        let skull = place(head), r = 0.115 * scale
        context.fill(Path(ellipseIn: CGRect(x: Double(skull.x) - r, y: Double(skull.y) - r, width: r * 2, height: r * 2)),
                     with: .color(Palette.figure))
        arm(turn + .pi, Palette.figureNear)
    }

    private func limb(_ context: inout GraphicsContext, _ points: [CGPoint], _ width: Double, _ color: Color) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}
