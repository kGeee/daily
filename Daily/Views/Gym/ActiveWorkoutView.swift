import SwiftUI
import SwiftData

/// The workout you're in. On iPhone that's the lift screen, with the whole list one tap away; the Mac shows
/// the list, since there's nothing to lift there.
@MainActor
struct ActiveWorkoutView: View {
    @Environment(\.scenePhase) private var scenePhase
    let session: WorkoutSession
    var onFinish: (WorkoutSession) -> Void = { _ in }
    /// Shows the rest of the app while the workout keeps running. Nil where there's a tab bar for that.
    var onLeave: (() -> Void)?

    @Query private var allSets: [SetLog]
    @Query private var overrides: [DayTypeOverride]
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @State private var runner: WorkoutRunner
    @State private var sheet: WorkoutSheet?
    /// Opened once the sheet that asked for it has closed.
    @State private var nextSheet: WorkoutSheet?
    /// Finishing or discarding, held until the open sheet has closed.
    @State private var afterClose: (() -> Void)?

    /// Pass a `runner` to keep Undo and the exercise you jumped to while this screen comes and goes.
    init(session: WorkoutSession, onFinish: @escaping (WorkoutSession) -> Void = { _ in },
         runner: WorkoutRunner? = nil, onLeave: (() -> Void)? = nil) {
        self.session = session
        self.onFinish = onFinish
        self.onLeave = onLeave
        if let runner {
            _runner = State(initialValue: runner)
        } else {
            _runner = State(initialValue: WorkoutRunner(session: session))
        }
    }

    var body: some View {
        // Read here so that closing a sheet redraws the screen: a changed equipment pick lives in UserDefaults.
        let _ = sheet
        screen
            .overlay { if session.isPaused { PausedOverlay(session: session, onResume: { runner.resume() }, onLeave: onLeave) } }
            .animation(.snappy(duration: 0.3), value: session.isPaused)
            .sensoryFeedback(.success, trigger: runner.logged)
            .sensoryFeedback(.warning, trigger: runner.restsFinished)
            .sheet(item: $sheet, onDismiss: {
                if let action = afterClose {
                    afterClose = nil
                    action()
                    return
                }
                // Numbers typed in the list reach the Lock Screen card too.
                runner.push()
                sheet = nextSheet
                nextSheet = nil
            }) { which in
                switch which {
                case .list:
                    WorkoutListView(runner: runner, allSets: allSets, note: note, isSheet: true,
                                    open: { nextSheet = $0; sheet = nil }, onFinish: finish, onDiscard: discard)
                case .exercise(let name):
                    ExerciseSheet(runner: runner, exercise: name) { nextSheet = .swap(name) }
                case .add:
                    ExercisePickerSheet(title: "Add exercise", exclude: session.exercises) { name in
                        runner.add(name, history: allSets)
                    }
                case .swap(let old):
                    ExercisePickerSheet(title: "Swap \(old)", exclude: session.exercises) { name in
                        runner.swap(old, for: name, history: allSets)
                    }
                }
            }
            .task { runner.catchUp() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { runner.catchUp() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .gymLiveChanged)) { _ in runner.catchUp() }
    }

    @ViewBuilder
    private var screen: some View {
        if Platform.isMac || session.allSets.isEmpty {
            // Cardio days have no sets to lift, so they start on the list with the treadmill on top.
            WorkoutListView(runner: runner, allSets: allSets, note: note, isSheet: false,
                            open: { sheet = $0 }, onFinish: finish, onDiscard: discard, onLeave: onLeave)
        } else if let set = runner.current {
            LiftStage(face: face(set), rest: runner.rest, undoLabel: undoLabel, actions: LiftActions(
                log: { reps in if let now = runner.current { runner.log(now, reps: reps) } },
                undo: { runner.undo() },
                setWeight: { runner.setWeight($0) },
                skipRest: { runner.skipRest() },
                setRest: { runner.setRest($0) },
                openExercise: { sheet = .exercise(set.exercise) },
                openList: { sheet = .list },
                pause: { runner.pause() },
                leave: onLeave))
        } else {
            FinishStage(session: session, done: runner.doneSets, undoLabel: undoLabel,
                        onUndo: { runner.undo() }, onOpenList: { sheet = .list }, onFinish: finish, onLeave: onLeave)
        }
    }

    private func finish() {
        closeSheetThen {
            runner.finish()
            onFinish(session)
        }
    }

    private func discard() {
        closeSheetThen { runner.discard() }
    }

    /// The summary can't open, and the workout can't be deleted, while a sheet about it is still sliding away.
    private func closeSheetThen(_ action: @escaping () -> Void) {
        nextSheet = nil
        guard sheet != nil else {
            action()
            return
        }
        afterClose = action
        sheet = nil
    }

    private var undoLabel: String? {
        runner.lastSet.map { GymUnits.count($0.reps, $0.exercise) + " logged" }
    }

    // MARK: What the lift screen shows

    private func face(_ set: SetLog) -> LiftFace {
        let kind = LoadKind.of(set.exercise)
        let mine = runner.sets(of: set.exercise).filter { $0.isWarmup == set.isWarmup }
        let number = (mine.firstIndex { $0 === set } ?? 0) + 1
        let last = GymHistory.lastSets(for: set.exercise, excluding: session.persistentModelID, in: allSets)
        let earlier = LiftProgress.sets(from: allSets.filter { $0.exercise == set.exercise && !$0.isWarmup })
        let target = set.isWarmup ? nil : Coach.target(lastSets: last)
        let reason: String
        if let target, target.weight == set.weight, target.reps == set.reps {
            // "+5 lb, you hit all 10s" reads on from "Aim for 8 reps:".
            reason = target.reason.prefix(1).lowercased() + target.reason.dropFirst()
        } else {
            reason = ""
        }
        return LiftFace(
            dayName: session.dayName, note: note, clockStart: session.clockStart,
            pausedElapsed: session.isPaused ? session.activeSeconds() : nil, marks: marks(current: set),
            setLabel: (set.isWarmup ? "Warm-up " : "Set ") + "\(number) of \(mine.count)",
            exercise: set.exercise, trend: LiftTrend.make(LiftProgress.points(for: set.exercise, in: earlier)),
            kind: kind, weight: set.weight,
            plates: kind == .barbell ? (Plates.perSide(total: set.weight, bar: Plates.barWeight)?.plates ?? []) : [],
            aim: max(set.reps, 1), reason: reason, isTimed: GymUnits.isTimed(set.exercise))
    }

    private func marks(current: SetLog) -> [[LiftMark]] {
        session.exercises.compactMap { name -> [LiftMark]? in
            let sets = runner.sets(of: name).filter { !$0.isWarmup || $0 === current }
            guard !sets.isEmpty else { return nil }
            return sets.map { $0 === current ? .current : ($0.isDone ? .done : .todo) }
        }
    }

    /// When to wrap up for the ride home on gym days, else the calories so far.
    private var note: String {
        if let next = nextDeparture {
            let leaveBy = next.leaveBy ?? next.start
            return "Wrap up by " + leaveBy.formatted(date: .omitted, time: .shortened) + " for " + next.title
        }
        return "\(Burn.estimate(for: session)) cal so far"
    }

    private var nextDeparture: TimelineBlock? {
        let planner = DayPlanner(pattern: pattern, overrides: overrides)
        guard planner.type(for: session.date) == .gym else { return nil }
        return planner.blocks(for: session.date, lunchNote: nil, dinnerNote: nil)
            .first { $0.isDeparture && $0.start > Date() && $0.category != .gym }
    }
}

/// What's open over the workout.
enum WorkoutSheet: Identifiable, Hashable {
    case list
    case exercise(String)
    case add
    case swap(String)

    var id: String {
        switch self {
        case .list: return "list"
        case .exercise(let name): return "exercise-" + name
        case .add: return "add"
        case .swap(let name): return "swap-" + name
        }
    }
}

/// Covers the workout while it's paused.
struct PausedOverlay: View {
    let session: WorkoutSession
    var onResume: () -> Void
    var onLeave: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "pause.fill")
                .font(.daily(size: 34, weight: .bold))
                .frame(width: 88, height: 88)
                .background(Palette.heroOn.opacity(0.16), in: Circle())
            Text("Paused")
                .font(.daily(size: 46, weight: .bold))
                .tracking(-1.6)
            Text(Pomodoro.clock(session.activeSeconds().rounded(.down)) + " so far. The clock, rest and treadmill are stopped.")
                .font(.daily(size: 17))
                .opacity(0.92)
                .multilineTextAlignment(.center)
            Button("Resume", action: onResume)
                .buttonStyle(SpotButtonStyle())
                .frame(maxWidth: 360)
                .padding(.top, 10)
            if let onLeave {
                Button(action: onLeave) {
                    Text("Leave it paused")
                        .font(.daily(size: 15, weight: .bold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Palette.heroOn)
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Palette.spotGym.ignoresSafeArea() }
        .transition(.opacity)
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - The whole workout as a list

/// Every exercise and set with numbers to type, cardio, and the things you do to the workout itself.
@MainActor
struct WorkoutListView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    let runner: WorkoutRunner
    let allSets: [SetLog]
    let note: String
    let isSheet: Bool
    /// Opens another sheet (after this one closes, when this is one).
    var open: (WorkoutSheet) -> Void
    var onFinish: () -> Void
    var onDiscard: () -> Void
    /// The way out while it keeps running, when this is the whole screen.
    var onLeave: (() -> Void)?

    @State private var confirmDiscard = false
    @State private var savedToTemplate = false

    private var session: WorkoutSession { runner.session }
    private var template: WorkoutTemplate? { templates.first { $0.name == session.templateName && !$0.isCardio } }
    private var isCardioDay: Bool { session.exercises.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if !isSheet, let rest = runner.rest { RestBar(rest: rest, runner: runner) }
                if isCardioDay { cardio }
                ForEach(session.exercises, id: \.self) { exercise in
                    ExerciseCard(runner: runner, exercise: exercise, allSets: allSets,
                                 onOpen: { open(.exercise(exercise)) },
                                 onDoNow: jump(to: exercise))
                }
                wideButton("Add exercise", symbol: "plus") { open(.add) }
                if !isCardioDay { cardio }
                saveToTemplate
                SlideToFinish(action: onFinish)
                Button("Discard workout") { confirmDiscard = true }
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.plain)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: onDiscard)
        } message: {
            Text("Its sets are deleted too.")
        }
    }

    private func jump(to exercise: String) -> (() -> Void)? {
        guard isSheet else { return nil }
        return {
            runner.jump(to: exercise)
            dismiss()
        }
    }

    private var cardio: some View {
        CardioCard(session: session, onChange: { runner.push() })
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            if !isSheet, let onLeave { LeaveWorkoutButton(action: onLeave) }
            VStack(alignment: .leading, spacing: 2) {
                Text(session.dayName)
                    .font(.daily(size: 28, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Text(note)
                    .font(.daily(size: 15))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            if isSheet {
                Button("Done") { dismiss() }
                    .font(.daily(.headline))
                    .foregroundStyle(Palette.gymText)
                    .frame(minHeight: 44)
            } else {
                Text(session.clockStart, style: .timer)
                    .font(.daily(.title3).weight(.bold).monospacedDigit())
                    .foregroundStyle(Palette.gymText)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90, minHeight: 44, alignment: .trailing)
                Button { runner.pause() } label: {
                    Image(systemName: "pause.fill")
                        .font(.daily(size: 16, weight: .bold))
                        .foregroundStyle(Palette.gymText)
                        .frame(width: 44, height: 44)
                        .background(Palette.gymTint, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause workout")
            }
        }
        .padding(.top, 8)
    }

    /// Shows up only when today's exercises differ from the template's.
    @ViewBuilder
    private var saveToTemplate: some View {
        if let template, !session.exercises.isEmpty, savedToTemplate || template.exercises != session.exercises {
            wideButton(savedToTemplate ? "Saved to \(template.name)" : "Save these exercises to \(template.name)",
                       symbol: savedToTemplate ? "checkmark" : "square.and.arrow.down") {
                template.exercises = session.exercises
                savedToTemplate = true
            }
        }
    }

    private func wideButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(SpotPillStyle(fill: Palette.card, ink: Palette.ink))
    }
}

/// The rest countdown over the list.
@MainActor
struct RestBar: View {
    let rest: GymRest
    let runner: WorkoutRunner

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Rest").font(.daily(size: 14, weight: .bold)).opacity(0.85)
                    Text(Pomodoro.clock(rest.remaining(at: timeline.date)))
                        .font(.daily(size: 28, weight: .bold).monospacedDigit())
                    if !rest.next.isEmpty {
                        Text("Next: " + rest.next)
                            .font(.daily(size: 14))
                            .opacity(0.85)
                            .lineLimit(1)
                    }
                }
                Spacer()
                pill("Add 30 sec") { runner.extendRest() }
                pill("Skip") { runner.skipRest() }
            }
            .foregroundStyle(Palette.heroOn)
            .liftCard(padding: 14, fill: Palette.spotGym)
        }
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(SpotPillStyle(fill: Palette.heroOn.opacity(0.16), ink: Palette.heroOn))
    }
}

/// One exercise in the list: its figure and trend on top (tap for progress and changes), then its sets.
@MainActor
struct ExerciseCard: View {
    let runner: WorkoutRunner
    let exercise: String
    let allSets: [SetLog]
    var onOpen: () -> Void
    /// Goes to this exercise on the lift screen; nil where there isn't one.
    var onDoNow: (() -> Void)?

    var body: some View {
        let kind = LoadKind.of(exercise)
        let sets = runner.sets(of: exercise)
        let working = sets.filter { !$0.isWarmup }
        let isCurrent = runner.current?.exercise == exercise

        VStack(alignment: .leading, spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    MoveTile(exercise: exercise, size: 58, isMoving: isCurrent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(exercise)
                            .font(.daily(size: 17, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                        Text(LiftTrend.make(LiftProgress.points(for: exercise, in: LiftProgress.sets(from: allSets))).text)
                            .font(.daily(size: 14, weight: .bold))
                            .foregroundStyle(Palette.gymText)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.daily(size: 16, weight: .bold))
                        .foregroundStyle(Palette.gymText)
                        .frame(width: 44, height: 44)
                        .background(Palette.gymTint, in: Circle())
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Progress, how to do it, swap, warm-ups and order")

            HStack(spacing: 8) {
                Text("Set").frame(width: 34, alignment: .leading)
                Text(kind.weightLabel.lowercased()).frame(maxWidth: .infinity, alignment: .leading)
                Text(GymUnits.isTimed(exercise) ? "Seconds" : "Reps").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 44, height: 1)
            }
            .font(.daily(size: 14, weight: .bold))
            .foregroundStyle(Palette.muted)

            ForEach(sets) { entry in
                SetRow(entry: entry, label: label(for: entry, in: working),
                       onToggle: { runner.toggled(entry) }, onDelete: { runner.delete(entry) })
            }

            if kind == .barbell, let next = sets.first(where: { !$0.isDone }) ?? working.last,
               let plates = Plates.label(total: next.weight, bar: Plates.barWeight) {
                Label("Plates for \(Coach.format(next.weight)): \(plates)", systemImage: "circle.circle")
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.muted)
            }

            HStack(spacing: 8) {
                smallButton("Add set") { runner.addSet(to: exercise) }
                if let onDoNow, sets.contains(where: { !$0.isDone }) {
                    smallButton(isCurrent ? "You’re here" : "Do this now", action: onDoNow)
                }
            }
        }
        .liftCard()
        .overlay {
            if isCurrent && onDoNow != nil {
                RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Palette.gym, lineWidth: 2)
            }
        }
    }

    private func label(for entry: SetLog, in working: [SetLog]) -> String {
        if entry.isWarmup { return "W" }
        return "\((working.firstIndex { $0 === entry } ?? entry.index) + 1)"
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(SpotPillStyle(fill: Palette.card2, ink: Palette.ink))
    }
}

struct SetRow: View {
    @Bindable var entry: SetLog
    var label: String = ""
    /// Checked or unchecked.
    var onToggle: () -> Void = {}
    var onDelete: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Text(label.isEmpty ? "\(entry.index + 1)" : label)
                .font(.daily(size: 15, weight: .bold))
                .foregroundStyle(entry.isWarmup ? Palette.muted : Palette.ink)
                .frame(width: 34, alignment: .leading)
            TextField("0", value: $entry.weight, format: .number)
                .platformKeyboard(.decimalPad)
                .font(.daily(.body).weight(.bold))
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(Palette.card2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            TextField("0", value: $entry.reps, format: .number)
                .platformKeyboard(.numberPad)
                .font(.daily(.body).weight(.bold))
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(Palette.card2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Button {
                entry.isDone.toggle()
                onToggle()
            } label: {
                Image(systemName: "checkmark")
                    .font(.daily(size: 16, weight: .bold))
                    .foregroundStyle(entry.isDone ? Palette.heroOn : Palette.gymText)
                    .frame(width: 44, height: 40)
                    .background(entry.isDone ? Palette.spotGym : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(entry.isDone ? Palette.spotGym : Palette.gym, lineWidth: 2)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.isDone ? "Mark set not done" : "Mark set done")
        }
        .padding(4)
        .background(entry.isDone ? Palette.gymTint : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contextMenu {
            Button("Delete set", role: .destructive, action: onDelete)
        }
    }
}

/// A chevron that shows the rest of the app and leaves the workout running.
struct LeaveWorkoutButton: View {
    var ink = Palette.ink
    var fill = Palette.card
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.down")
                .font(.daily(size: 16, weight: .bold))
                .foregroundStyle(ink)
                .frame(width: 44, height: 44)
                .background(fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Leave the workout running")
    }
}

extension View {
    /// The workout's cards, rounder than `card()`.
    func liftCard(padding: CGFloat = 16, fill: Color = Palette.card) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
