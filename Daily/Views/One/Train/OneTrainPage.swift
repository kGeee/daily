#if os(iOS)
import SwiftUI
import SwiftData

/// What's open over the Train tab.
enum OneTrainSheet: Identifiable {
    case other, coach, lifts, moves, new
    case edit(WorkoutTemplate)

    var id: String {
        switch self {
        case .other: return "other"
        case .coach: return "coach"
        case .lifts: return "lifts"
        case .moves: return "moves"
        case .new: return "new"
        // Not the name: saving a new one would open the sheet again.
        case .edit: return "edit"
        }
    }
}

extension Notification.Name {
    /// "Back to your workout" from another page: Train shows the running one again, even if it's already the open tab.
    static let oneOpenWorkout = Notification.Name("daily.oneOpenWorkout")
}

/// Holds on to the running workout while you look at the rest of the app, so Undo and the lift you jumped
/// to are still there when you come back.
@MainActor
final class OneWorkoutKeeper {
    private var kept: WorkoutRunner?

    func runner(for session: WorkoutSession) -> WorkoutRunner {
        if let kept, kept.session === session { return kept }
        let new = WorkoutRunner(session: session)
        kept = new
        return new
    }
}

/// The Train tab. While a workout runs it takes the whole screen.
@MainActor
struct OneTrainPage: View {
    @Environment(\.modelContext) private var context
    @Environment(OneShell.self) private var shell: OneShell?
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]

    @State private var keeper = OneWorkoutKeeper()
    /// The running workout you've stepped out of for now.
    @State private var leftAt: Date?
    @State private var finished: WorkoutSession?
    @State private var sheet: OneTrainSheet?
    /// Opened once the sheet that asked for it has closed.
    @State private var nextSheet: OneTrainSheet?
    @State private var stepEdit: StepDayEdit?
    @State private var toast: OneToast?

    var body: some View {
        OneScope { data in screen(data) }
            .task {
                seedIfNeeded()
                GymSync.clearIfGone(sessions: sessions)
            }
            .onChange(of: shell?.tab) { _, tab in
                // Coming back to Train goes straight back to the workout.
                if tab == .gym { leftAt = nil } else { finished = nil }
            }
            .onReceive(NotificationCenter.default.publisher(for: .oneOpenWorkout)) { _ in leftAt = nil }
            .sheet(item: $sheet, onDismiss: {
                sheet = nextSheet
                nextSheet = nil
            }) { which in sheetView(which) }
            .sheet(item: $stepEdit) { edit in StepDayEditor(edit: edit) }
    }

    @ViewBuilder
    private func screen(_ data: OneData) -> some View {
        if let running = data.openSession, leftAt != running.date {
            ActiveWorkoutView(session: running, onFinish: { done in finished = done },
                              runner: keeper.runner(for: running), onLeave: { leave(running) })
                .id(running.date)
                .oneBar(.hidden)
                .toolbar(.hidden, for: .navigationBar)
        } else if let finished {
            OneWorkoutDonePage(session: finished, data: data) { self.finished = nil }
        } else {
            home(data)
        }
    }

    @ViewBuilder
    private func sheetView(_ which: OneTrainSheet) -> some View {
        switch which {
        case .other:
            OneOtherWorkoutSheet(onPick: { template in
                sheet = nil
                start(template)
            }, onOpen: { next in
                nextSheet = next
                sheet = nil
            })
            .presentationDragIndicator(.visible)
        case .coach: CoachSheet()
        case .lifts: AllLiftsSheet(summaries: LiftProgress.summaries(LiftProgress.sets(from: allSets())))
        case .moves: MovesLibraryView()
        case .new: TemplateEditor(template: nil)
        case .edit(let template): TemplateEditor(template: template)
        }
    }

    // MARK: The page

    private func home(_ data: OneData) -> some View {
        let items = data.items(on: data.now)
        let workout = items.first { $0.kind == .workout && !$0.done }
        return OnePage("") {
            OneDayStrip(data: data)
            hero(workout, items: items, data)
            protein(workout, items: items, data)
            if workout != nil, data.openSession == nil { lifts(data) }
            week(data)
            progress(data)
            rows(data)
        }
        .oneHeader("Train") { OneGear() }
        .oneToast($toast)
    }

    @ViewBuilder
    private func hero(_ workout: OneThing.Item?, items: [OneThing.Item], _ data: OneData) -> some View {
        if let running = data.openSession {
            runningHero(running)
        } else if let done = data.session(on: data.now) {
            doneHero(done, data)
        } else if let workout {
            dueHero(workout, data)
        } else {
            restHero(checked: items.contains { $0.kind == .workout }, data)
        }
    }

    private func runningHero(_ session: WorkoutSession) -> some View {
        let sets = session.allSets.filter { !$0.isWarmup }
        let done = sets.filter(\.isDone).count
        let length = OneTrain.length(minutes: session.activeMinutes)
        let sofar = "\(done) of \(OneTrain.sets(sets.count)) done, \(OneTrain.inSentence(length)) in."
        let current: String? = sets.isEmpty ? nil : keeper.runner(for: session).current?.exercise
        return OneHeroCard(fill: Palette.spotGym) {
            if let current { figure(current, workout: session.templateName) }
            title(session.templateName + (session.isPaused ? " is paused" : " is running"))
            line(sets.isEmpty ? "\(length) so far." : sofar)
            bigButton("Back to your workout") { leftAt = nil }
        }
    }

    private func doneHero(_ session: WorkoutSession, _ data: OneData) -> some View {
        let done = session.allSets.filter { $0.isDone && !$0.isWarmup }
        let length = OneTrain.inSentence(OneTrain.length(minutes: session.activeMinutes))
        return OneHeroCard(fill: Palette.spotGym) {
            title(session.templateName + " is done")
            line(done.isEmpty ? "You trained for \(length)." : "\(OneTrain.sets(done.count)) in \(length).")
            if let label = OneTrainWords.eatNext(data) {
                bigButton(label) { shell?.tab = .today }
            }
            quietRow {
                OneQuietButton("See it all") { finished = session }
                OneQuietButton("Train again") { sheet = .other }
            }
        }
    }

    private func dueHero(_ item: OneThing.Item, _ data: OneData) -> some View {
        let name = data.workoutName(on: data.now)
        let template = data.template(named: name)
        let first = template?.exercises.first
        return OneHeroCard(fill: Palette.spotGym) {
            figure(first, workout: name ?? "")
            title((name ?? "Training") + " at " + item.start.formatted(date: .omitted, time: .shortened))
            line(firstLine(first, data))
            if let template {
                bigButton("Start with " + OneTrain.inSentence(first ?? template.name)) { start(template) }
            } else {
                bigButton("Pick a workout") { sheet = .other }
            }
            quietRow {
                OneQuietButton("Change time") { changeTime(item, data) }
                OneQuietButton("Rest today") {
                    toast = OneToast("Rest today", undo: MealLog.rest(step: item.id, on: data.now))
                }
                OneQuietButton("Swap") { sheet = .other }
            }
        }
    }

    private func restHero(checked: Bool, _ data: OneData) -> some View {
        let next = OneTrain.nextDay(after: data.now) { data.trains(on: $0) }
        let name = data.workoutName(on: data.now)
        let template = data.template(named: name)
        return OneHeroCard(fill: Palette.spotGym) {
            title(checked ? "Training is checked off" : "Rest today")
            line(restLine(next, data))
            if let template {
                bigButton(name.map { "Train \(OneTrain.inSentence($0)) anyway" } ?? "Train anyway") { start(template) }
            } else {
                bigButton("Pick a workout") { sheet = .other }
            }
            quietRow {
                if next == nil {
                    NavigationLink { OneTrainingDaysPage() } label: { quietLabel("Pick your days") }
                        .buttonStyle(.plain)
                }
                OneQuietButton("Something else") { sheet = .other }
            }
        }
    }

    private func restLine(_ next: Date?, _ data: OneData) -> String {
        guard let next else { return "You haven’t picked any training days yet." }
        let name = data.workoutName(on: next) ?? "Training"
        let start = data.blocks(on: next).first { OneThing.kind(of: $0) == .workout }?.start
        let time = start.map { " at " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
        return name + " is " + OneTrain.dayName(next, now: data.now) + time + "."
    }

    private func firstLine(_ exercise: String?, _ data: OneData) -> String {
        guard let exercise else { return "No lifts in it yet. You can add them as you go." }
        let last = GymHistory.lastSets(for: exercise, excluding: nil, in: data.sets)
        return OneTrain.firstLift(exercise, plan: Coach.plan(for: exercise, last: last), isNew: last.isEmpty,
                                  kind: LoadKind.of(exercise), bar: Plates.barWeight)
    }

    private func changeTime(_ item: OneThing.Item, _ data: OneData) {
        guard let block = data.blocks(on: data.now).first(where: { $0.id == item.id }) else { return }
        stepEdit = StepDayEdit(block: block, day: data.now)
    }

    // MARK: Pieces of the orange card

    private func figure(_ exercise: String?, workout: String) -> some View {
        OneLiftPicture(exercise: exercise, workout: workout)
            .frame(maxWidth: .infinity)
            .frame(height: 170)
            .padding(.bottom, 12)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 32, weight: .bold))
            .tracking(-0.8)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 17))
            .opacity(0.92)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            .padding(.bottom, 14)
    }

    private func bigButton(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).lineLimit(1).minimumScaleFactor(0.7) }
            .buttonStyle(SpotButtonStyle())
    }

    private func quietRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 4) { content() }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .padding(.bottom, -8)
    }

    private func quietLabel(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 15, weight: .bold))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    // MARK: Protein

    private func protein(_ workout: OneThing.Item?, items: [OneThing.Item], _ data: OneData) -> some View {
        let eaten = data.proteinEaten(on: data.now)
        let after = workout.flatMap { training in
            items.first { $0.kind == .meal && !$0.done && $0.start >= training.start }
        }
        let meal = after ?? OneTrain.nextMeal(at: data.now, items: items)
        return Button { shell?.tab = .food } label: {
            HStack(spacing: 13) {
                Image(systemName: "fork.knife").font(.daily(size: 17, weight: .semibold)).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(eaten > 0 ? "You’ve had \(eaten) g of protein" : "No protein logged yet today")
                        .font(.daily(size: 17, weight: .bold))
                    if let meal {
                        Text(mealLine(meal, lead: after == nil ? "Next" : "Afterwards", data)).font(.daily(size: 14))
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                OneChevron()
            }
            .foregroundStyle(Palette.foodText)
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .frame(minHeight: 60)
            .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Food")
    }

    private func mealLine(_ meal: OneThing.Item, lead: String, _ data: OneData) -> String {
        let name = OneTrainWords.name(of: meal, data)
        let grams = data.protein(of: meal.title).map { ", \($0) g" } ?? ""
        return lead + ": " + OneTrain.inSentence(name) + grams
    }

    // MARK: What you'll do

    @ViewBuilder
    private func lifts(_ data: OneData) -> some View {
        if let template = data.template(named: data.workoutName(on: data.now)) {
            let exercises = template.exercises
            OneTitle("What you’ll do") {
                Button("Change") { sheet = .edit(template) }
            }
            if exercises.isEmpty {
                OneNote("No lifts yet. Tap Change to add some.")
            } else {
                OneCard {
                    ForEach(Array(exercises.enumerated()), id: \.offset) { index, exercise in
                        if index > 0 { OneDivider() }
                        NavigationLink { OneLiftPage(exercise: exercise) } label: { liftRow(exercise, data) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func liftRow(_ exercise: String, _ data: OneData) -> some View {
        let last = GymHistory.lastSets(for: exercise, excluding: nil, in: data.sets)
        let why = Coach.target(lastSets: last).map { OneTrain.why($0) } ?? "First time, start easy"
        let first = Coach.plan(for: exercise, last: last).first
        let amount = first.map { OneTrain.amount(weight: $0.weight, reps: $0.reps, exercise: exercise) } ?? ""
        return OneRow(exercise, detail: why, lead: {
            MoveTile(exercise: exercise, size: 60, isMoving: false, onTint: true).accessibilityHidden(true)
        }, trail: {
            Text(amount).font(.daily(size: 17, weight: .bold)).fixedSize()
        })
    }

    // MARK: This week

    @ViewBuilder
    private func week(_ data: OneData) -> some View {
        OneTitle("This week") {
            NavigationLink("Change days") { OneTrainingDaysPage() }
        }
        OneCard {
            HStack(alignment: .top, spacing: 6) {
                ForEach(data.week(of: data.now), id: \.self) { day in weekDay(day, data) }
            }
            .padding(.vertical, 10)
        }
    }

    private func weekDay(_ day: Date, _ data: OneData) -> some View {
        let isToday = Calendar.current.isDate(day, inSameDayAs: data.now)
        let session = data.session(on: day)
        let isDone = session?.finishedAt != nil
        let name: String = session?.templateName ?? (data.trains(on: day) ? (data.workoutName(on: day) ?? "") : "")
        let spoken = "\(day.formatted(.dateTime.weekday(.wide))), \(name.isEmpty ? "rest" : name)"
        return VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(name.isEmpty ? Palette.card2 : (isDone ? Palette.spotGym : Palette.gymTint))
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    Text(name)
                        .font(.daily(size: 13, weight: .bold))
                        .foregroundStyle(isDone ? Palette.heroOn : Palette.gymText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 3)
                }
            Text(day.formatted(.dateTime.weekday(.narrow)))
                .font(.daily(size: 14, weight: .bold))
                .foregroundStyle(isToday ? Palette.ink : Palette.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? spoken + ", done" : spoken)
    }

    // MARK: Progress and the rest

    @ViewBuilder
    private func progress(_ data: OneData) -> some View {
        if let rise = OneTrain.bestRise(in: LiftProgress.sets(from: data.sets), now: data.now) {
            OneTitle(OneTrain.title(rise, now: data.now))
            NavigationLink { OneLiftPage(exercise: rise.exercise) } label: {
                OneCard {
                    OneLiftChart(rise: rise)
                        .frame(height: 150)
                        .padding(.vertical, 10)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func rows(_ data: OneData) -> some View {
        OneCard {
            if data.sets.contains(where: { $0.isDone && !$0.isWarmup }) {
                Button { sheet = .lifts } label: {
                    OneRow("All lifts", detail: "How each one is going", symbol: "chart.line.uptrend.xyaxis")
                }
                .buttonStyle(.plain)
                OneDivider()
            }
            Button { sheet = .moves } label: {
                OneRow("How to do every move", detail: "\(MoveLibrary.all.count) moves, with a figure for each", symbol: "figure.strengthtraining.traditional")
            }
            .buttonStyle(.plain)
            OneDivider()
            NavigationLink { OneRecentWorkoutsPage() } label: {
                OneRow("Recent workouts", detail: lastWorkout(data), symbol: "clock.arrow.circlepath")
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 10)
    }

    private func lastWorkout(_ data: OneData) -> String {
        guard let last = data.sessions.first(where: { $0.finishedAt != nil }) else { return "Finished ones show up here" }
        return "Last: " + last.templateName + ", " + last.date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: Actions

    private func allSets() -> [SetLog] { (try? context.fetch(FetchDescriptor<SetLog>())) ?? [] }

    private func leave(_ session: WorkoutSession) {
        // A number still being typed in the list is kept too.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        leftAt = session.date
    }

    private func start(_ template: WorkoutTemplate) {
        leftAt = nil
        finished = nil
        // One workout at a time: this just goes back to the one that's running.
        guard !sessions.contains(where: { $0.finishedAt == nil }) else { return }
        WorkoutStarter.start(template, allSets: allSets(), context: context)
    }

    /// The first workouts, for someone who opens Train for the first time.
    private func seedIfNeeded() {
        guard templates.isEmpty else { return }
        for (i, starter) in WorkoutTemplate.starters.enumerated() {
            context.insert(WorkoutTemplate(name: starter.name, order: i,
                                           exercises: starter.exercises, isCardio: starter.isCardio))
        }
    }
}

#endif
