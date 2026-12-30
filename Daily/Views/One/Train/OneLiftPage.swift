#if os(iOS)
import SwiftUI
import SwiftData

/// How one lift has gone, and why today's weight.
struct OneLiftPage: View {
    let exercise: String

    @State private var picking = false
    @State private var showHistory = false
    @State private var toast: OneToast?

    var body: some View {
        OneScope { data in page(data) }
            .oneToast($toast)
            .sheet(isPresented: $showHistory) { ExerciseHistoryView(exercise: exercise) }
    }

    private func page(_ data: OneData) -> some View {
        let logs = data.sets.filter { $0.exercise == exercise }.sorted { $0.index < $1.index }
        let sets = LiftProgress.sets(from: logs)
        let points = LiftProgress.points(for: exercise, in: sets)
        let rise = OneTrain.rise(exercise, in: sets, now: data.now)
        let holders = data.templates.filter { $0.exercises.contains(exercise) }

        return OnePage(exercise) {
            OneLiftPicture(exercise: exercise, onFill: false)
                .frame(maxWidth: .infinity)
                .frame(height: 190)
            headline(points, rise, now: data.now)
            if let rise { OneLiftChart(rise: rise).frame(height: 160) }
            history(points, data)
            more(points, holders: holders)
        }
        .sheet(isPresented: $picking) {
            ExercisePickerSheet(title: "Swap \(exercise)", exclude: holders.flatMap(\.exercises)) { name in
                swap(for: name, in: holders)
            }
        }
    }

    @ViewBuilder
    private func headline(_ points: [LiftPoint], _ rise: OneTrain.Rise?, now: Date) -> some View {
        Text(headlineText(points, rise, now: now))
            .font(.daily(size: 32, weight: .bold))
            .tracking(-0.8)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if points.isEmpty { OneNote("Start light. What you lift shows up here after your first set.") }
    }

    private func headlineText(_ points: [LiftPoint], _ rise: OneTrain.Rise?, now: Date) -> String {
        if let rise { return OneTrain.headline(rise, now: now) }
        guard let last = points.last else { return "First time" }
        if points.count == 1 { return "Done once so far" }
        return "Last done " + last.date.formatted(.dateTime.month(.wide).day())
    }

    // MARK: Planned and past

    private func history(_ points: [LiftPoint], _ data: OneData) -> some View {
        let past = Array(points.reversed().prefix(12))
        return OneCard {
            planned(data)
            ForEach(past) { point in
                OneDivider()
                OneRow(OneTrain.setsLine(point.sets), detail: point.date.formatted(.dateTime.month(.abbreviated).day())) {
                    EmptyView()
                }
            }
        }
    }

    private func planned(_ data: OneData) -> some View {
        let last = GymHistory.lastSets(for: exercise, excluding: nil, in: data.sets)
        let plan = Coach.plan(for: exercise, last: last)
        let first = plan.first ?? (weight: 0.0, reps: 10)
        let when = isToday(data) ? "Today" : "Next time"
        let why = Coach.target(lastSets: last).map { OneTrain.why($0) } ?? "A first try, change it as you go"
        let amount = OneTrain.amount(weight: first.weight, reps: first.reps, exercise: exercise)
        return OneRow(amount + ", " + OneTrain.sets(plan.count), detail: when + ". " + why + ".") {
            Text("Planned").font(.daily(size: 15)).foregroundStyle(Palette.muted)
        }
    }

    private func isToday(_ data: OneData) -> Bool {
        guard data.trains(on: data.now), data.session(on: data.now)?.finishedAt == nil else { return false }
        let template = data.template(named: data.workoutName(on: data.now))
        return template?.exercises.contains(exercise) == true
    }

    // MARK: More

    private func more(_ points: [LiftPoint], holders: [WorkoutTemplate]) -> some View {
        OneCard {
            NavigationLink { OneFormPage(exercise: exercise) } label: {
                OneRow("How to do it", detail: "The move, slowed down, and what to watch", symbol: "figure.strengthtraining.traditional")
            }
            .buttonStyle(.plain)
            if !points.isEmpty {
                OneDivider()
                Button { showHistory = true } label: {
                    OneRow("Records", detail: "Your best sets and every workout", symbol: "trophy")
                }
                .buttonStyle(.plain)
            }
            if !holders.isEmpty {
                OneDivider()
                Button { picking = true } label: {
                    OneRow("Swap this lift", detail: alternatives, symbol: "arrow.left.arrow.right")
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Two moves for the same muscles.
    private var alternatives: String {
        guard let move = MoveLibrary.match(exercise) else { return "Pick another one for your workouts" }
        let names = MoveLibrary.all.filter { $0.group == move.group && $0.name != move.name }.prefix(2).map(\.name)
        guard let first = names.first else { return "Pick another one for your workouts" }
        return names.count > 1 ? first + ", " + OneTrain.inSentence(names[1]) : first
    }

    private func swap(for name: String, in holders: [WorkoutTemplate]) {
        let before: [(template: WorkoutTemplate, exercises: [String])] = holders.map { (template: $0, exercises: $0.exercises) }
        for template in holders where !template.exercises.contains(name) {
            template.exercises = template.exercises.map { $0 == exercise ? name : $0 }
        }
        toast = OneToast("\(name) takes its place") {
            for old in before { old.template.exercises = old.exercises }
        }
    }
}

#endif
