import SwiftUI
import SwiftData

struct ActiveWorkoutView: View {
    @Environment(\.modelContext) private var context
    @Bindable var session: WorkoutSession
    @Query private var allSets: [SetLog]
    @Query private var overrides: [DayTypeOverride]
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage("pref.restSeconds") private var restSeconds = 90
    @State private var confirmDiscard = false
    /// Mirrors `SharedStore.activeRest` (it can also be skipped from the Lock Screen).
    @State private var rest: GymRest? = SharedStore.activeRest
    @State private var restFinished = 0
    @State private var picker: PickerMode?
    @State private var history: LiftRef?
    @State private var form: FormMove?

    enum PickerMode: Identifiable, Equatable {
        case add
        case swap(String)
        var id: String {
            switch self {
            case .add: return "add"
            case .swap(let name): return "swap-" + name
            }
        }
    }

    private var template: WorkoutTemplate? { templates.first { $0.name == session.templateName && !$0.isCardio } }

    var onFinish: (WorkoutSession) -> Void = { _ in }

    private var isGymDay: Bool {
        DayPlanner(pattern: pattern, overrides: overrides).type(for: session.date) == .gym
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                statusBar
                if isGymDay { trainBanner }
                ForEach(session.exercises, id: \.self) { exercise in
                    ExerciseCard(session: session, exercise: exercise, allSets: allSets, onSetDone: {
                        startRest()
                    }, onAction: { action in
                        switch action {
                        case .history: history = LiftRef(name: exercise)
                        case .form(let move): form = move
                        case .swap: picker = .swap(exercise)
                        }
                    })
                }
                Button {
                    picker = .add
                } label: {
                    Label("Add exercise", systemImage: "plus")
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.gymText)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Palette.gymTint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                cardioCard
                Button {
                    RestController.stop()
                    rest = nil
                    let now = Date()
                    session.caloriesBurned = Burn.estimate(for: session, until: now)
                    session.finishedAt = now
                    onFinish(session)
                } label: {
                    Text("Finish workout")
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Palette.gym, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: restFinished)
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                RestController.stop()
                context.delete(session)
            }
        }
        .sheet(item: $picker) { mode in
            switch mode {
            case .add:
                ExercisePickerSheet(title: "Add exercise", exclude: session.exercises) { name in
                    session.addExercise(name)
                    addStarterSets(for: name)
                }
            case .swap(let old):
                ExercisePickerSheet(title: "Swap \(old)", exclude: session.exercises) { name in
                    swap(old, for: name)
                }
            }
        }
        .sheet(item: $history) { ref in ExerciseHistoryView(exercise: ref.name) }
        .sheet(item: $form) { move in FormGuideSheet(move: move) }
        .task { resumeRest() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { resumeRest() }
        }
    }

    // MARK: Changing exercises

    /// Three sets planned from last time (or the coach's target), like starting a workout does.
    private func addStarterSets(for exercise: String) {
        let last = GymHistory.lastSets(for: exercise, excluding: session.persistentModelID, in: allSets)
        let plan: [(Double, Int)]
        if let target = Coach.target(lastSets: last) {
            plan = Array(repeating: (target.weight, target.reps), count: max(last.count, 3))
        } else if !last.isEmpty {
            plan = last.map { ($0.weight, $0.reps) }
        } else {
            plan = [(0, 10), (0, 10), (0, 10)]
        }
        for (index, entry) in plan.enumerated() {
            let log = SetLog(exercise: exercise, index: index, weight: entry.0, reps: entry.1)
            context.insert(log)
            log.session = session
        }
    }

    /// Swaps the exercise. Sets you've already done keep the old name's numbers but move to the new name;
    /// unfinished sets are re-planned for the new exercise.
    private func swap(_ old: String, for new: String) {
        let pending = session.allSets.filter { $0.exercise == old && !$0.isDone }
        let anyDone = session.allSets.contains { $0.exercise == old && $0.isDone }
        session.swapExercise(old, for: new)
        guard session.exercises.contains(new), !anyDone else { return }
        for set in pending { context.delete(set) }
        addStarterSets(for: new)
    }

    private func saveToTemplate() {
        template?.exercises = session.exercises
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(text: "Gym · started " + session.date.formatted(date: .omitted, time: .shortened))
                Text("\(session.templateName) day")
                    .font(.daily(size: 30, weight: .heavy))
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                SectionLabel(text: "Elapsed")
                Text(session.date, style: .timer)
                    .font(.daily(.title3).weight(.heavy).monospacedDigit())
                    .foregroundStyle(Palette.gymText)
            }
            Menu {
                Button("Add exercise", systemImage: "plus") { picker = .add }
                if let template, template.exercises != session.exercises {
                    Button("Save exercises to \(template.name)", systemImage: "square.and.arrow.down") { saveToTemplate() }
                }
                Button("Discard workout", role: .destructive) { confirmDiscard = true }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.daily(.title3))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.top, 8)
    }

    // MARK: Rest timer and calories

    private func startRest() {
        let next = WorkoutFlow.nextSetLabel(exercises: session.exercises, sets: session.allSets)
        RestController.start(seconds: restSeconds, next: next, workout: "\(session.templateName) day")
        rest = SharedStore.activeRest
        if let rest { watch(rest.end) }
    }

    private func extendRest() {
        RestController.extend(by: 30)
        rest = SharedStore.activeRest
        if let rest { watch(rest.end) }
    }

    private func skipRest() {
        RestController.stop()
        rest = nil
    }

    /// Picks up a rest started earlier (or skipped from the Lock Screen while away).
    private func resumeRest() {
        if RestController.settle() { restFinished += 1 }
        rest = SharedStore.activeRest
        if let rest { watch(rest.end) }
    }

    /// Clears the rest when it runs out, if it hasn't been changed in the meantime.
    private func watch(_ end: Date) {
        Task {
            try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow, 0)))
            guard rest?.end == end else { return }
            RestController.settle()
            rest = nil
            restFinished += 1
        }
    }

    private var statusBar: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            HStack(spacing: 12) {
                if let rest, rest.isRunning(at: tl.date) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("REST").font(.daily(.caption2).weight(.heavy)).opacity(0.7)
                        Text(Pomodoro.clock(rest.end.timeIntervalSince(tl.date)))
                            .font(.daily(size: 26, weight: .heavy).monospacedDigit())
                        if !rest.next.isEmpty {
                            Text("Next: " + rest.next)
                                .font(.daily(.caption))
                                .opacity(0.75)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button("+30s") { extendRest() }
                    .font(.daily(.subheadline).weight(.bold))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Palette.bg.opacity(0.15), in: Capsule())
                    Button("Skip") { skipRest() }
                        .font(.daily(.subheadline).weight(.bold))
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Palette.bg.opacity(0.15), in: Capsule())
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("BURNED SO FAR").font(.daily(.caption2).weight(.heavy)).opacity(0.7)
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill").foregroundStyle(Palette.gym)
                            Text("\(Burn.estimate(for: session, until: tl.date)) cal")
                                .font(.daily(size: 22, weight: .heavy).monospacedDigit())
                        }
                    }
                    Spacer()
                    Text("Check off a set to start a \(restSeconds)s rest")
                        .font(.daily(.caption))
                        .opacity(0.7)
                        .multilineTextAlignment(.trailing)
                }
            }
            .foregroundStyle(Palette.bg)
            .card(padding: 14, fill: Palette.ink)
            .buttonStyle(.plain)
        }
    }

    /// Your next way home today, from the gym-day routine.
    private var nextDeparture: TimelineBlock? {
        DayPlanner(pattern: pattern, overrides: overrides)
            .blocks(for: session.date, lunchNote: nil, dinnerNote: nil)
            .first { $0.isDeparture && $0.start > Date() && $0.category != .gym }
    }

    @ViewBuilder
    private var trainBanner: some View {
        if let next = nextDeparture {
            let leaveBy = next.leaveBy ?? next.start
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(next.title + " · " + (next.isEstimate ? "~" : "") + next.start.formatted(date: .omitted, time: .shortened))
                        .font(.daily(.subheadline).weight(.bold))
                    Text("Wrap up by " + leaveBy.formatted(date: .omitted, time: .shortened) + " to make it")
                        .font(.daily(.caption))
                        .opacity(0.75)
                }
                Spacer()
            }
            .foregroundStyle(Palette.bg)
            .card(padding: 14, fill: Palette.ink)
        }
    }

    private var cardioCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Cardio")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CardioKind.allCases) { kind in
                        ChoiceChip(title: kind.title, isOn: session.cardioKindRaw == kind.rawValue, tint: Palette.gym) {
                            session.cardioKindRaw = session.cardioKindRaw == kind.rawValue ? "" : kind.rawValue
                        }
                    }
                }
            }
            Stepper(value: $session.cardioMinutes, in: 0...180, step: 5) {
                Text(session.cardioMinutes == 0 ? "None" : "\(session.cardioMinutes) min")
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.ink)
            }
            TextField("e.g. Incline walk, 12%, 3.0 mph", text: $session.cardioNote)
                .font(.daily(.subheadline))
                .padding(10)
                .background(Palette.card2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .card()
    }
}

/// What an exercise card asks its workout to do.
enum ExerciseCardAction {
    case history
    case form(FormMove)
    case swap
}

struct ExerciseCard: View {
    @Environment(\.modelContext) private var context
    let session: WorkoutSession
    let exercise: String
    let allSets: [SetLog]
    var onSetDone: () -> Void = {}
    var onAction: (ExerciseCardAction) -> Void = { _ in }
    @State private var pickedKind: LoadKind?

    private var kind: LoadKind { pickedKind ?? LoadKind.of(exercise) }

    /// Warm-ups first, then working sets.
    private var sets: [SetLog] {
        session.allSets.filter { $0.exercise == exercise }
            .sorted { ($0.isWarmup ? 0 : 1, $0.index) < ($1.isWarmup ? 0 : 1, $1.index) }
    }

    private var working: [SetLog] { sets.filter { !$0.isWarmup } }

    var body: some View {
        let last = GymHistory.lastSets(for: exercise, excluding: session.persistentModelID, in: allSets)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Button { onAction(.history) } label: {
                    Text(exercise)
                        .font(.daily(.headline).weight(.heavy))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(GymHistory.summary(last) ?? "First time")
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
                menu
            }
            HStack(spacing: 8) {
                Text("SET").frame(width: 34, alignment: .leading)
                Text(kind.weightLabel).frame(maxWidth: .infinity, alignment: .leading)
                Text("REPS").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 44, height: 1)
            }
            .font(.daily(.caption2).weight(.bold))
            .foregroundStyle(Palette.muted)

            if let target = Coach.target(lastSets: last),
               working.contains(where: { !$0.isDone && ($0.weight != target.weight || $0.reps != target.reps) }) {
                Button {
                    for set in working where !set.isDone {
                        set.weight = target.weight
                        set.reps = target.reps
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                        Text("Coach: \(Coach.format(target.weight)) × \(target.reps) · \(target.reason)")
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Text("Apply").font(.daily(.footnote).weight(.heavy))
                    }
                    .font(.daily(.footnote).weight(.semibold))
                    .foregroundStyle(Palette.gymText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Palette.gymTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            ForEach(sets) { entry in
                SetRow(entry: entry, label: label(for: entry), onDone: onSetDone)
            }

            if kind == .barbell, let next = sets.first(where: { !$0.isDone }) ?? working.last,
               let plates = Plates.label(total: next.weight, bar: Plates.barWeight) {
                Label("Plates for \(Coach.format(next.weight)): \(plates)", systemImage: "circle.circle")
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.muted)
            }

            Button {
                addSet()
            } label: {
                Text("+ Add set")
                    .font(.daily(.footnote).weight(.bold))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Palette.idle, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    )
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    private var menu: some View {
        Menu {
            Button("Progress", systemImage: "chart.xyaxis.line") { onAction(.history) }
            if let move = FormMove.match(exercise) {
                Button("How to do it", systemImage: "figure.strengthtraining.traditional") { onAction(.form(move)) }
            }
            if kind != .bodyweight {
                Button("Add warm-up sets", systemImage: "flame") { addWarmups() }
            }
            Button("Swap exercise", systemImage: "arrow.left.arrow.right") { onAction(.swap) }
            Button("Move up", systemImage: "arrow.up") { session.moveExercise(exercise, by: -1) }
                .disabled(session.exercises.first == exercise)
            Button("Move down", systemImage: "arrow.down") { session.moveExercise(exercise, by: 1) }
                .disabled(session.exercises.last == exercise)
            Picker("Equipment", selection: Binding(get: { kind }, set: { new in
                LoadKind.set(new, for: exercise)
                pickedKind = new
            })) {
                ForEach(LoadKind.allCases) { k in
                    Label(k.title, systemImage: k.symbol).tag(k)
                }
            }
            Button("Remove exercise", systemImage: "trash", role: .destructive) {
                for set in session.removeExercise(exercise) { context.delete(set) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.daily(.subheadline).weight(.bold))
                .foregroundStyle(Palette.muted)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
    }

    private func label(for entry: SetLog) -> String {
        if entry.isWarmup { return "W" }
        return "\((working.firstIndex(where: { $0.persistentModelID == entry.persistentModelID }) ?? entry.index) + 1)"
    }

    private func addSet() {
        let previous = working.last
        let entry = SetLog(exercise: exercise, index: WorkoutFlow.nextIndex(sets),
                           weight: previous?.weight ?? 0, reps: previous?.reps ?? 10)
        context.insert(entry)
        entry.session = session
    }

    /// Replaces unfinished warm-ups with a ramp up to the first working weight.
    private func addWarmups() {
        guard let work = working.first(where: { !$0.isDone })?.weight ?? working.first?.weight else { return }
        for old in sets where old.isWarmup && !old.isDone { context.delete(old) }
        let plan = Warmup.plan(workWeight: work, kind: kind, bar: Plates.barWeight)
        for (i, step) in plan.enumerated() {
            let entry = SetLog(exercise: exercise, index: i - plan.count, weight: step.weight, reps: step.reps)
            entry.isWarmup = true
            context.insert(entry)
            entry.session = session
        }
    }
}

struct SetRow: View {
    @Environment(\.modelContext) private var context
    @Bindable var entry: SetLog
    var label: String = ""
    var onDone: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Text(label.isEmpty ? "\(entry.index + 1)" : label)
                .font(.daily(.subheadline).weight(.heavy))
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
                if entry.isDone {
                    entry.date = .now
                    onDone()
                }
            } label: {
                Image(systemName: "checkmark")
                    .font(.daily(size: 16, weight: .heavy))
                    .foregroundStyle(entry.isDone ? Palette.onAccent : Palette.gym)
                    .frame(width: 44, height: 40)
                    .background(entry.isDone ? Palette.gym : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Palette.gym, lineWidth: 2)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.isDone ? "Mark set not done" : "Mark set done")
        }
        .padding(4)
        .background(entry.isDone ? Palette.gymTint : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contextMenu {
            Button("Delete set", role: .destructive) { context.delete(entry) }
        }
    }
}
