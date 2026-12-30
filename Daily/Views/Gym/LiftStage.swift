import SwiftUI

/// Where a set stands on the row of marks along the top.
enum LiftMark {
    case done, current, todo
}

/// Everything the lift screen writes, worked out once per change so dragging stays smooth.
struct LiftFace {
    var dayName: String
    /// Under the name: when to wrap up, or calories so far.
    var note: String
    var clockStart: Date
    /// Frozen elapsed seconds while paused.
    var pausedElapsed: Double?
    var marks: [[LiftMark]]
    /// "Set 2 of 3".
    var setLabel: String
    var exercise: String
    var trend: LiftTrend
    var kind: LoadKind
    var weight: Double
    var plates: [Double]
    var aim: Int
    /// Why that aim: "you hit all 10s".
    var reason: String
    var isTimed: Bool

    var countUnit: String { isTimed ? "sec" : "reps" }
}

/// What the lift screen asks its workout to do.
struct LiftActions {
    var log: (Int) -> Void
    var undo: () -> Void
    var setWeight: (Double) -> Void
    var skipRest: () -> Void
    var setRest: (Double) -> Void
    var openExercise: () -> Void
    var openList: () -> Void
    var pause: () -> Void
}

/// Sizes and places on the lift screen. The design is 393 points wide with 760 to use between the status bar
/// and the bottom; everything scales from there.
private struct LiftLayout {
    let size: CGSize
    let kind: LoadKind

    var u: CGFloat { min(size.width / 393, 1.35) }
    var k: CGFloat { size.height / 760 }
    /// For type and drawings, so nothing outgrows a short or narrow screen.
    var s: CGFloat { min(u, k * 1.06) }

    func y(_ design: CGFloat) -> CGFloat { design * k }

    /// The bottom of the weight when it's resting.
    var base: CGFloat {
        switch kind {
        case .barbell: return y(554) + 85 * s
        case .dumbbell: return y(620)
        case .kettlebell: return y(650)
        case .machine: return y(620)
        case .bodyweight: return y(668)
        }
    }

    /// How far up the aim is.
    var rise: CGFloat { y(226) }
    var rackY: CGFloat { y(718) }
    var touchTop: CGFloat { y(232) }
    var restBottom: CGFloat { y(640) }
    var restTop: CGFloat { y(236) }

    func restLevel(_ fraction: Double) -> CGFloat { restBottom + (restTop - restBottom) * CGFloat(fraction) }
}

/// The workout screen: lift the weight to the reps you did and let go. That logs the set, and the rest drains
/// down the screen.
struct LiftStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let face: LiftFace
    let rest: GymRest?
    /// "8 reps logged", for Undo.
    let undoLabel: String?
    let actions: LiftActions

    /// Reps lifted so far, following the finger.
    @State private var lift: Double = 0
    @GestureState private var isDragging = false
    @GestureState private var isDraggingRest = false
    /// Seconds of rest while the line is being dragged.
    @State private var grabbed: Double?
    @State private var grabStart: Double?
    /// Weight when the stack's pin was picked up.
    @State private var pinStart: Double?
    @State private var isLogging = false
    @State private var typing = false
    @State private var typedWeight: Double = 0
    @State private var spokenReps: Int?

    private var aim: Double { Double(max(face.aim, 1)) }
    /// 0 with the weight down, 1 as soon as it's properly up.
    private var act: Double { min(lift * 1.6 / (face.isTimed ? 5 : 1), 1) }
    private var isResting: Bool { rest != nil }

    var body: some View {
        GeometryReader { geo in
            let layout = LiftLayout(size: geo.size, kind: face.kind)
            ZStack(alignment: .topLeading) {
                faceText(layout, isWet: false)
                faceText(layout, isWet: true)
                    .background { Palette.gym.padding(.bottom, -240) }
                    .mask(alignment: .top) { levelShape(layout) }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                gear(layout)
                touchArea(layout)
                if isResting { restControls(layout) }
                figureTile(layout)
                rack(layout)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(.named("stage"))
        }
        // Everything has its place on this screen, so type stays the size it was laid out for.
        .dynamicTypeSize(.large)
        .ignoresSafeArea(.keyboard)
        .background { Palette.bg.ignoresSafeArea() }
        .onChange(of: isDragging) { _, dragging in
            guard !dragging else { return }
            // A drag the system cancelled never ends by itself.
            pinStart = nil
            if lift > 0 && !isLogging { drop() }
        }
        .onChange(of: isDraggingRest) { _, dragging in
            if !dragging { letGoOfRest() }
        }
        .onChange(of: isResting) { letGoOfRest() }
        .onChange(of: face.exercise + face.setLabel) { spokenReps = nil }
        .sensoryFeedback(.selection, trigger: Int(lift.rounded()))
        .sensoryFeedback(.impact(weight: .heavy), trigger: lift == aim) { _, reached in reached }
        .alert("Weight in pounds", isPresented: $typing) {
            TextField("0", value: $typedWeight, format: .number)
                .platformKeyboard(.decimalPad)
            Button("Set") { actions.setWeight(max(typedWeight, 0)) }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Words

    private func faceText(_ layout: LiftLayout, isWet: Bool) -> some View {
        LiftWords(face: face, layout: layout, isWet: isWet, rest: rest, grabbed: grabbed, lift: lift, act: act, aim: aim,
                  actions: actions, onWeight: typeWeight)
    }

    /// The orange part: under the weight while you lift, and the rest that's left while you rest.
    @ViewBuilder
    private func levelShape(_ layout: LiftLayout) -> some View {
        if let rest {
            if reduceMotion || rest.isPaused || grabbed != nil {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    LevelWave(level: restLevel(rest, layout, at: timeline.date), phase: 0, swell: 0)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                    LevelWave(level: restLevel(rest, layout, at: timeline.date), phase: CGFloat(time * 2), swell: 7)
                }
            }
        } else {
            LevelWave(level: liftLevel(layout), phase: 1, swell: 3)
        }
    }

    private func restLevel(_ rest: GymRest, _ layout: LiftLayout, at date: Date) -> CGFloat {
        if let grabbed {
            let total = max(rest.end.timeIntervalSince(rest.start), 1)
            return layout.restLevel(min(max(grabbed / total, 0), 1.08))
        }
        let level = layout.restLevel(rest.level(at: date))
        // It rises into place when the rest starts.
        let age = date.timeIntervalSince(rest.start)
        guard age < 0.6, !rest.isPaused, !reduceMotion else { return level }
        let left: CGFloat = 1 - CGFloat(max(age, 0) / 0.6)
        let bottom: CGFloat = layout.size.height + 30
        return bottom + (level - bottom) * (1 - left * left)
    }

    private func liftLevel(_ layout: LiftLayout) -> CGFloat {
        let bottom = layout.size.height + 120
        let bodyOfWeight: CGFloat = face.kind == .barbell ? 85 * layout.s : (face.kind == .dumbbell ? gearHeight(layout) / 2 : -2)
        let y = layout.base - liftOffset(layout) - bodyOfWeight
        return bottom + (y - bottom) * CGFloat(act)
    }

    private func liftOffset(_ layout: LiftLayout) -> CGFloat { layout.rise * CGFloat(lift / aim) }

    // MARK: The weight

    private func gearHeight(_ layout: LiftLayout) -> CGFloat {
        if face.kind == .bodyweight { return 250 * layout.s }
        return GearView.height(kind: face.kind.rawValue, weight: face.weight, plates: face.plates) * layout.s
    }

    @ViewBuilder
    private func gear(_ layout: LiftLayout) -> some View {
        let height = gearHeight(layout)
        let isBar = face.kind == .barbell
        let middle = (isBar ? layout.base - 85 * layout.s : layout.base - height / 2) - liftOffset(layout)
        ZStack {
            if face.kind == .machine {
                // The rod the stack hangs from, seen while it moves, and the plates that stay down.
                Rectangle()
                    .fill(Palette.gearSoft)
                    .frame(width: 6 * layout.s, height: 900)
                    .position(x: layout.size.width / 2, y: middle - height / 2 - 450)
                    .opacity(act)
                VStack(spacing: layout.s) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 3 * layout.s)
                            .fill(Palette.gearSoft)
                            .frame(width: 150 * layout.s, height: 11 * layout.s)
                    }
                }
                .opacity(0.55)
                .position(x: layout.size.width / 2, y: layout.base + 19 * layout.s)
            }
            if face.kind == .bodyweight {
                bodyFigure(layout, height: height)
                    .position(x: layout.size.width / 2, y: middle)
            } else {
                GearView(kind: face.kind.rawValue, weight: face.weight, plates: face.plates, unit: layout.s,
                         colors: .init(steel: Palette.gearSoft, dark: Palette.gear, mid: Palette.gearMid, label: Palette.onGear),
                         font: { .daily(size: $0, weight: .bold) })
                    .position(x: layout.size.width / 2, y: middle)
                    .animation(.snappy(duration: 0.3), value: face.weight)
            }
            if face.kind == .machine, !isResting {
                Circle()
                    .fill(Palette.gear)
                    .frame(width: 26 * layout.s, height: 26 * layout.s)
                    .overlay { Circle().fill(Palette.gearSoft).padding(7 * layout.s) }
                    .position(pinPlace(layout))
                    .opacity(1 - act)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func pinPlace(_ layout: LiftLayout) -> CGPoint {
        CGPoint(x: layout.size.width / 2 + 100 * layout.s, y: layout.base - 8 * layout.s)
    }

    @ViewBuilder
    private func bodyFigure(_ layout: LiftLayout, height: CGFloat) -> some View {
        if let move = MoveLibrary.match(face.exercise) {
            let through = lift >= aim || lift < 0.02 ? 0 : lift.truncatingRemainder(dividingBy: 1)
            MoveFigureView(move: move, rep: face.isTimed ? (lift > 0 ? 0.4 : 0) : through, inset: 0.03)
                .frame(width: min(300 * layout.s, layout.size.width - 40), height: height)
        } else {
            Image(systemName: face.kind.symbol)
                .font(.daily(size: 110 * layout.s, weight: .semibold))
                .foregroundStyle(Palette.gear)
                .frame(height: height, alignment: .bottom)
        }
    }

    // MARK: Lifting

    private func touchArea(_ layout: LiftLayout) -> some View {
        // It stops above the rack, so a missed plate doesn't log a set.
        let bottom = isResting ? layout.size.height : layout.rackY - 38 * layout.s
        return Color.clear
            .contentShape(Rectangle())
            .frame(width: layout.size.width, height: max(bottom - layout.touchTop, 44))
            .offset(y: layout.touchTop)
            .onTapGesture(coordinateSpace: .named("stage")) { place in
                // The big number is under this; tapping it types a weight.
                if !isResting, place.y < layout.y(236) + 104 * layout.s { typeWeight() } else { tapped() }
            }
            .gesture(liftGesture(layout))
            .accessibilityElement()
            .accessibilityLabel(isResting ? "Resting" : "\(face.exercise), \(face.setLabel)")
            .accessibilityValue(GymUnits.count(spokenReps ?? face.aim, face.exercise))
            .accessibilityHint("Swipe up or down for the reps you did, then double-tap to log the set.")
            .accessibilityAction { tapped() }
            .accessibilityAdjustableAction { direction in
                let step = face.isTimed ? 5 : 1
                let now = spokenReps ?? face.aim
                switch direction {
                case .increment: spokenReps = now + step
                case .decrement: spokenReps = max(now - step, 1)
                @unknown default: break
                }
            }
    }

    private func liftGesture(_ layout: LiftLayout) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("stage"))
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in dragged(value, layout) }
            .onEnded { _ in released() }
    }

    private func dragged(_ value: DragGesture.Value, _ layout: LiftLayout) {
        guard !isLogging else { return }
        if face.kind == .machine, !isResting, lift == 0 {
            let pin = pinPlace(layout)
            let near = abs(value.startLocation.x - pin.x) < 40 && abs(value.startLocation.y - pin.y) < 40
            if near || pinStart != nil {
                let start = pinStart ?? face.weight
                pinStart = start
                let step = GearView.rowWeight(start)
                let rows = Double((-value.translation.height / (14 * layout.s)).rounded())
                actions.setWeight(max(start + rows * step, step))
                return
            }
        }
        // Lifting while you rest means you're ready; a small or downward drag doesn't.
        if isResting {
            guard value.translation.height < -24 else { return }
            actions.skipRest()
        }
        let perRep = layout.rise / CGFloat(aim)
        let most = aim + (face.isTimed ? 60 : 6)
        var reps = Double(-value.translation.height / perRep)
        reps = min(max(reps, 0), most)
        // The aim holds on a little, so it's easy to land on.
        if abs(reps - aim) < (face.isTimed ? 2.5 : 0.45) { reps = aim }
        lift = reps
    }

    private func released() {
        if pinStart != nil {
            pinStart = nil
            return
        }
        guard !isLogging else { return }
        let reps = LiftWords.count(lift, face: face)
        drop()
        if reps >= 1 { actions.log(reps) }
    }

    /// A tap on the weight logs the aim (or the reps picked with VoiceOver).
    private func tapped() {
        guard !isResting, !isLogging else { return }
        let reps = spokenReps ?? face.aim
        spokenReps = nil
        isLogging = true
        withAnimation(.snappy(duration: 0.28)) { lift = Double(reps) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.32))
            drop()
            isLogging = false
            actions.log(max(reps, 1))
        }
    }

    private func typeWeight() {
        typedWeight = face.weight
        typing = true
    }

    private func letGoOfRest() {
        grabbed = nil
        grabStart = nil
    }

    private func drop() {
        withAnimation(reduceMotion ? nil : .bouncy(duration: 0.5)) { lift = 0 }
    }

    // MARK: Around the weight

    private func figureTile(_ layout: LiftLayout) -> some View {
        let isShown = isResting || face.kind != .bodyweight
        return Button(action: actions.openExercise) {
            MoveTile(exercise: face.exercise, size: (isResting ? 118 : 88) * layout.s)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("How to do \(face.exercise), progress and swaps")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 18)
        .offset(y: layout.y(90))
        .opacity(isShown ? 1 - act : 0)
        .allowsHitTesting(isShown && act == 0)
        .animation(.snappy(duration: 0.4), value: isResting)
    }

    @ViewBuilder
    private func restControls(_ layout: LiftLayout) -> some View {
        if let rest, !rest.isPaused {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                let y = restLevel(rest, layout, at: timeline.date)
                // The whole line can be dragged; the handle shows where.
                Image(systemName: "chevron.up.chevron.down")
                    .font(.daily(size: 17, weight: .bold))
                    .foregroundStyle(Palette.onGear)
                    .frame(width: 50, height: 44)
                    .background(Palette.gear, in: Capsule())
                    .padding(.trailing, 13)
                    .frame(width: layout.size.width, height: 56, alignment: .trailing)
                    .contentShape(Rectangle())
                    .position(x: layout.size.width / 2, y: min(max(y, layout.y(60)), layout.size.height - 30))
                    .gesture(restGesture(rest, layout))
                    .accessibilityElement()
                    .accessibilityLabel("Rest")
                    .accessibilityValue("\(Int(rest.remaining(at: timeline.date))) seconds left")
                    .accessibilityAdjustableAction { direction in
                        let left = rest.remaining(at: Date())
                        if direction == .increment { actions.setRest(left + 15) } else { actions.setRest(max(left - 15, 1)) }
                    }
            }
            Button("Skip rest", action: actions.skipRest)
                .font(.daily(.subheadline).weight(.bold))
                .foregroundStyle(Palette.onAccent)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background(Palette.onAccent.opacity(0.22), in: Capsule())
                .buttonStyle(.plain)
                .position(x: layout.size.width / 2, y: layout.rackY)
        }
        if let undoLabel {
            Button(action: actions.undo) {
                Text(undoLabel + ". Undo")
                    .font(.daily(size: 15 * layout.s, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(Palette.card, in: Capsule())
            }
            .buttonStyle(.plain)
            .position(x: layout.size.width / 2, y: layout.y(408))
        }
    }

    private func restGesture(_ rest: GymRest, _ layout: LiftLayout) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("stage"))
            .updating($isDraggingRest) { _, dragging, _ in dragging = true }
            .onChanged { value in
                let start = grabStart ?? rest.remaining(at: Date())
                grabStart = start
                let total = max(rest.end.timeIntervalSince(rest.start), 30)
                let perPoint = total / Double(layout.restBottom - layout.restTop)
                grabbed = min(max(start - Double(value.translation.height) * perPoint, 0), 600)
            }
            .onEnded { _ in
                guard let seconds = grabbed else { return }
                letGoOfRest()
                if seconds < 5 { actions.skipRest() } else { actions.setRest(seconds) }
            }
    }

    private func rack(_ layout: LiftLayout) -> some View {
        LiftRack(kind: face.kind, weight: face.weight, hasPlates: !face.plates.isEmpty, scale: layout.s,
                 onWeight: actions.setWeight)
            .frame(width: layout.size.width - 24)
            .position(x: layout.size.width / 2, y: layout.rackY)
            .opacity(isResting ? 0 : 1 - act)
            .allowsHitTesting(!isResting && act == 0)
    }
}

/// The orange level with a wavy top. It reaches past the bottom, under the tab bar.
private struct LevelWave: Shape {
    var level: CGFloat
    var phase: CGFloat
    var swell: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(level, swell) }
        set {
            level = newValue.first
            swell = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 24
        func y(_ i: Int) -> CGFloat {
            let turn: CGFloat = phase + CGFloat(i) / CGFloat(steps) * 5
            return level + sin(turn) * swell
        }
        path.move(to: CGPoint(x: rect.minX, y: y(0)))
        for i in 1...steps {
            path.addLine(to: CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(steps), y: y(i)))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY + 240))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY + 240))
        path.closeSubpath()
        return path
    }
}

/// The writing, drawn twice: dark above the orange level and light inside it.
private struct LiftWords: View {
    let face: LiftFace
    let layout: LiftLayout
    let isWet: Bool
    let rest: GymRest?
    let grabbed: Double?
    let lift: Double
    let act: Double
    let aim: Double
    let actions: LiftActions
    let onWeight: () -> Void

    private var ink: Color { isWet ? Palette.onAccent : Palette.ink }
    private var soft: Color { isWet ? Palette.onAccent.opacity(0.85) : Palette.muted }
    private var strong: Color { isWet ? Palette.onAccent : Palette.gymText }
    private var s: CGFloat { layout.s }

    var body: some View {
        ZStack(alignment: .topLeading) {
            header
            marks.offset(y: layout.y(48))
            title
                .offset(y: layout.y(88))
                .opacity(1 - act)
            if rest == nil {
                ladder
                weightAndAim.opacity(1 - act)
                count.opacity(act)
            } else {
                countdown
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(face.dayName)
                    .font(.daily(size: 24 * s, weight: .bold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(face.note)
                    .font(.daily(size: 13.5 * s))
                    .foregroundStyle(soft)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                elapsed
                    .font(.daily(size: 24 * s, weight: .bold).monospacedDigit())
                    .foregroundStyle(strong)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                Text("elapsed")
                    .font(.daily(size: 13.5 * s))
                    .foregroundStyle(soft)
            }
            Button(action: actions.pause) {
                Image(systemName: "pause.fill")
                    .font(.daily(size: 16, weight: .bold))
                    .foregroundStyle(strong)
                    .frame(width: 44, height: 44)
                    .background(isWet ? Palette.onAccent.opacity(0.22) : Palette.gymTint, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pause workout")
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(width: layout.size.width)
    }

    @ViewBuilder
    private var elapsed: some View {
        if let paused = face.pausedElapsed {
            Text(Pomodoro.clock(paused))
        } else {
            Text(face.clockStart, style: .timer)
        }
    }

    /// A mark for every set; opens the whole workout.
    private var marks: some View {
        Button(action: actions.openList) {
            HStack(spacing: 10) {
                HStack(spacing: 9) {
                    ForEach(Array(face.marks.enumerated()), id: \.offset) { _, exercise in
                        HStack(spacing: 3) {
                            ForEach(Array(exercise.enumerated()), id: \.offset) { _, mark in
                                Capsule()
                                    .fill(markColor(mark))
                                    .frame(height: mark == .current ? 14 : 9)
                                    .overlay {
                                        if mark == .current { Capsule().strokeBorder(strong, lineWidth: 2.5) }
                                    }
                            }
                        }
                    }
                }
                Image(systemName: "list.bullet")
                    .font(.daily(size: 15, weight: .bold))
                    .foregroundStyle(strong)
                    .frame(width: 34)
            }
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 20)
        .padding(.trailing, 18)
        .frame(width: layout.size.width)
        .accessibilityLabel("All sets and exercises")
    }

    private func markColor(_ mark: LiftMark) -> Color {
        switch mark {
        case .done: return isWet ? Palette.onAccent : Palette.gym
        case .current: return Color.clear
        case .todo: return isWet ? Palette.onAccent.opacity(0.35) : Palette.idle
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(rest == nil ? face.setLabel : "Next: " + face.setLabel.lowercased())
                .font(.daily(size: 14.5 * s, weight: .bold))
                .foregroundStyle(soft)
            Text(face.exercise)
                .font(.daily(size: (rest == nil ? 30 : 27) * s, weight: .bold))
                .foregroundStyle(ink)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Button(action: actions.openExercise) {
                HStack(spacing: 7) {
                    if face.trend.values.count > 1 {
                        Sparkline(values: face.trend.values)
                            .stroke(isWet ? Palette.onAccent : Palette.gym,
                                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 38, height: 14)
                    }
                    Text(face.trend.text)
                        .font(.daily(size: 14, weight: .bold))
                        .lineLimit(1)
                    Image(systemName: "chevron.right").font(.daily(size: 11, weight: .bold))
                }
                .foregroundStyle(strong)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(isWet ? Palette.onAccent.opacity(0.22) : Palette.card, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows your progress, how to do it, and swaps")
            .padding(.top, 3)
        }
        .frame(width: layout.size.width - (rest == nil ? 136 : 168) * s, alignment: .leading)
        .padding(.leading, 20)
    }

    private var weightAndAim: some View {
        VStack(spacing: 6 * layout.k) {
            Button(action: onWeight) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(bigNumber)
                        .font(.daily(size: 112 * s, weight: .heavy))
                        .foregroundStyle(ink)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: face.weight)
                    Text(bigUnit)
                        .font(.daily(size: 26 * s, weight: .bold))
                        .foregroundStyle(soft)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(height: 104 * s)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(face.weight > 0 ? "\(bigNumber) \(bigUnit)" : "No weight")
            .accessibilityHint("Type a weight")
            Text(aimText)
                .font(.daily(size: 17.5 * s, weight: .bold))
                .foregroundStyle(strong)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Label(hint, systemImage: "chevron.up")
                .font(.daily(size: 15 * s))
                .foregroundStyle(soft)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 24)
        .frame(width: layout.size.width)
        .offset(y: layout.y(236))
    }

    private var bigNumber: String {
        if face.weight > 0 { return (face.kind == .bodyweight ? "+" : "") + Coach.format(face.weight) }
        return "\(face.aim)"
    }

    private var bigUnit: String {
        guard face.weight > 0 else { return face.countUnit }
        return face.kind == .dumbbell ? "lb each" : "lb"
    }

    private var aimText: String {
        if face.weight <= 0 && face.kind != .bodyweight { return "Pick a weight you can do \(face.aim) times" }
        let start = face.weight > 0 ? "Aim for \(face.aim) \(face.countUnit)" : "Your aim"
        return face.reason.isEmpty ? start : start + ": " + face.reason
    }

    private var hint: String {
        let end = face.isTimed ? "to the seconds you held" : "to the reps you did"
        switch face.kind {
        case .barbell: return "Lift the bar " + end
        case .dumbbell: return "Lift the dumbbells " + end
        case .kettlebell: return "Lift the bell " + end
        case .machine: return "Lift the stack " + end
        case .bodyweight: return "Lift the figure " + end
        }
    }

    /// The reps (or seconds, in fives) for how far it's lifted.
    static func count(_ lift: Double, face: LiftFace) -> Int {
        if lift == Double(max(face.aim, 1)) { return max(face.aim, 1) }
        return face.isTimed ? Int((lift / 5).rounded()) * 5 : Int(lift.rounded())
    }

    /// The big count above the weight while it's going up.
    private var count: some View {
        let shown = Self.count(lift, face: face)
        let over = shown - face.aim
        let height = face.kind == .bodyweight ? 250 * s
            : GearView.height(kind: face.kind.rawValue, weight: face.weight, plates: face.plates) * s
        let top = layout.base - layout.rise * CGFloat(lift / aim) - (face.kind == .barbell ? 85 * s + height / 2 : height)
        return VStack(spacing: 0) {
            Text("\(shown)")
                .font(.daily(size: 124 * s, weight: .heavy))
                .frame(height: 112 * s)
            Text(over == 0 ? "on target" : (over > 0 ? "\(over) over target" : face.countUnit))
                .font(.daily(size: 17 * s, weight: .bold))
        }
        .foregroundStyle(ink)
        .frame(width: layout.size.width)
        .offset(x: face.kind == .machine ? -118 * s : 0,
                y: max(top - (face.kind == .machine ? 0 : 142 * s), layout.y(84)))
    }

    /// A tick for every rep up the right side, with a dotted line at the aim.
    private var ladder: some View {
        Canvas { context, size in
            let perRep = layout.rise / CGFloat(aim)
            let floor = layout.base - (face.kind == .barbell ? 85 * s : 0)
            let every = face.aim > 60 ? 15 : (face.aim > 12 ? 5 : 1)
            let last = face.aim + (face.isTimed ? 15 : 4)
            for rep in 1...max(last, 1) {
                let isAim = rep == face.aim
                guard isAim || rep % every == 0 else { continue }
                let y = floor - perRep * CGFloat(rep)
                var tick = Path()
                tick.move(to: CGPoint(x: size.width - (isAim ? 50 : 27), y: y))
                tick.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(tick, with: .color(ink.opacity(isAim ? 0.9 : 0.3)),
                               style: StrokeStyle(lineWidth: isAim ? 5 : 3, lineCap: .round))
                if isAim {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width - 60, y: y))
                    context.stroke(line, with: .color(ink.opacity(0.4)),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 7]))
                }
            }
        }
        .opacity(0.35 + act * 0.65)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var countdown: some View {
        VStack(spacing: 2) {
            Group {
                if let grabbed {
                    Text(Pomodoro.clock(grabbed))
                } else if let rest, let left = rest.pausedRemaining {
                    Text(Pomodoro.clock(left))
                } else if let rest {
                    Text(timerInterval: rest.start...rest.end, countsDown: true)
                }
            }
            .font(.daily(size: 108 * s, weight: .heavy).monospacedDigit())
            .foregroundStyle(ink)
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(height: 106 * s)
            Text("left. Drag the line to rest more or less.")
                .font(.daily(size: 15.5 * s, weight: .bold))
                .foregroundStyle(ink)
        }
        .frame(width: layout.size.width)
        .offset(y: layout.y(244))
        .allowsHitTesting(false)
    }
}

/// A small line through some numbers.
struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, let low = values.min(), let high = values.max() else { return path }
        let span = high - low
        for (i, value) in values.enumerated() {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(values.count - 1)
            let share = span > 0 ? CGFloat((value - low) / span) : 0.5
            let point = CGPoint(x: x, y: rect.maxY - rect.height * share)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// Changes the weight with what's in the gym: plates for a bar, the next dumbbells or bells, steps on a stack.
private struct LiftRack: View {
    let kind: LoadKind
    let weight: Double
    let hasPlates: Bool
    let scale: CGFloat
    let onWeight: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            switch kind {
            case .barbell:
                if hasPlates {
                    step("−", label: "Take the last plates off") { takePlateOff() }
                }
                ForEach([45, 25, 10, 5, 2.5], id: \.self) { plate in
                    PlateButton(plate: plate, scale: scale) { onWeight(max(weight, Plates.barWeight) + plate * 2) }
                }
            case .dumbbell:
                ForEach(LiftRack.near(weight, steps: LiftRack.dumbbells), id: \.self) { option(for: $0) }
            case .kettlebell:
                ForEach(LiftRack.near(weight, steps: Coach.bells), id: \.self) { option(for: $0) }
            case .machine:
                step("−10", label: "10 pounds less") { onWeight(max(weight - 10, 0)) }
                step("−5", label: "5 pounds less") { onWeight(max(weight - 5, 0)) }
                step("+5", label: "5 pounds more") { onWeight(weight + 5) }
                step("+10", label: "10 pounds more") { onWeight(weight + 10) }
            case .bodyweight:
                if weight > 0 { step("−5", label: "5 pounds less") { onWeight(max(weight - 5, 0)) } }
                step("+5 lb", label: "Add 5 pounds") { onWeight(weight + 5) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    static let dumbbells: [Double] = [2.5, 5, 7.5, 10, 12.5, 15, 17.5, 20, 22.5] + Array(stride(from: 25.0, through: 150, by: 5))

    /// The one you have and two either side.
    static func near(_ weight: Double, steps: [Double]) -> [Double] {
        guard weight > 0 else { return Array(steps.dropFirst(3).prefix(5)) }
        let below = Array(steps.filter { $0 < weight }.suffix(2))
        let above = steps.filter { $0 > weight }.prefix(4 - below.count)
        return below + [weight] + above
    }

    private func takePlateOff() {
        guard let smallest = Plates.perSide(total: weight, bar: Plates.barWeight)?.plates.last else { return }
        onWeight(weight - smallest * 2)
    }

    private func option(for value: Double) -> some View {
        let isOn = value == weight
        return Button { onWeight(value) } label: {
            Text(Coach.format(value))
                .font(.daily(size: 18 * scale, weight: .bold))
                .foregroundStyle(isOn ? Palette.onAccent : Palette.ink)
                .frame(maxWidth: 64)
                .frame(height: 56 * scale)
                .background(isOn ? Palette.gym : Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Coach.format(value)) pounds")
    }

    private func step(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.daily(size: 18 * scale, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 44 * scale)
                .padding(.horizontal, 8)
                .frame(height: 56 * scale)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A plate you tap, or flick up onto the bar.
private struct PlateButton: View {
    let plate: Double
    let scale: CGFloat
    let onAdd: () -> Void
    @State private var offset: CGSize = .zero

    var body: some View {
        let side = (42 + CGFloat(plate) * 0.45) * scale
        Text(Coach.format(plate))
            .font(.daily(size: 15 * scale, weight: .bold))
            .foregroundStyle(Palette.onGear)
            .frame(width: side, height: side)
            .background {
                Circle().fill(Palette.gear)
                Circle().strokeBorder(Palette.gearSoft, lineWidth: 5 * scale)
            }
            .contentShape(Circle())
            .offset(offset)
            .onTapGesture { onAdd() }
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { offset = $0.translation }
                    .onEnded { value in
                        if value.translation.height < -50 { onAdd() }
                        withAnimation(.snappy) { offset = .zero }
                    }
            )
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Add a pair of \(Coach.format(plate))s")
            .accessibilityAction { onAdd() }
    }
}
