#if os(iOS)
import SwiftUI
import SwiftData

/// The workout you just finished: how long, what went up, every lift, and what to eat now.
@MainActor
struct OneWorkoutDonePage: View {
    @Environment(OneShell.self) private var shell: OneShell?
    @Bindable var session: WorkoutSession
    let data: OneData
    let onClose: () -> Void

    @State private var toast: OneToast?

    var body: some View {
        let lifts = Self.lifts(of: session)
        OnePage(session.templateName + " is done", fill: Palette.spotGym) {
            DaySlices(now: slice, symbol: "checkmark", fill: Palette.spotGym)
                .frame(maxWidth: .infinity)
                .frame(height: 220)
            VStack(alignment: .leading, spacing: 4) {
                Text(OneTrain.length(minutes: session.activeMinutes))
                    .font(.daily(size: 46, weight: .bold))
                    .tracking(-1.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Text(sentence)
                    .font(.daily(size: 17))
                    .opacity(0.92)
                    .fixedSize(horizontal: false, vertical: true)
            }
            list(lifts)
        } action: {
            VStack(spacing: 2) {
                if let label = OneTrainWords.eatNext(data) {
                    Button { eat() } label: { Text(label).lineLimit(1).minimumScaleFactor(0.7) }
                        .buttonStyle(SpotButtonStyle())
                } else {
                    Button("Done", action: close).buttonStyle(SpotButtonStyle())
                }
                HStack(spacing: 4) {
                    health
                    share(lifts)
                    OneQuietButton("Close", action: close)
                }
            }
        }
        .oneToast($toast)
        // Saved on close so an edited calorie number is what Health gets.
        .onDisappear { WorkoutHealthSaver.saveIfNeeded(session) }
    }

    private func eat() {
        close()
        shell?.tab = .today
    }

    private func close() {
        endTyping()
        onClose()
    }

    /// The number pad has no return key, so a calorie number still being typed is taken here.
    private func endTyping() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: What happened

    private var slice: Int {
        let start = session.date
        return OneTrain.slice(start: start, end: session.finishedAt ?? data.now, workStart: MySchedule.workStart.on(start),
                              lunch: MySchedule.lunch.on(start), dinner: MySchedule.dinner.on(start))
    }

    private var working: [SetLog] { session.allSets.filter { !$0.isWarmup } }

    private var sentence: String {
        let done = LiftProgress.sets(from: working)
        let earlier = data.sets.filter { ($0.session?.date ?? $0.date) < session.date }
        var targets: [String: Coach.Target] = [:]
        for name in Set(done.map(\.exercise)) {
            targets[name] = Coach.target(lastSets: GymHistory.lastSets(for: name, excluding: session.persistentModelID, in: earlier))
        }
        let left = working.filter { !$0.isDone }.count
        return OneTrain.doneLine(setCount: done.count,
                                 gains: OneTrain.gains(done: done, earlier: LiftProgress.sets(from: earlier)),
                                 hitEveryRep: OneTrain.hitEveryRep(done: done, targets: targets, unfinished: left),
                                 cardio: cardio)
    }

    private var cardio: String? { OneTrain.cardio(minutes: session.cardioMinutes, kindRaw: session.cardioKindRaw) }

    struct Lift {
        var name: String
        var sets: String
    }

    /// Each lift with its finished sets, in the order of the workout.
    static func lifts(of session: WorkoutSession) -> [Lift] {
        let all = session.allSets
        return session.exercises.compactMap { name -> Lift? in
            let sets = LiftProgress.sets(from: WorkoutFlow.sets(of: name, in: all))
            return sets.isEmpty ? nil : Lift(name: name, sets: OneTrain.setsLine(sets))
        }
    }

    // MARK: The list

    private func list(_ lifts: [Lift]) -> some View {
        let bests = Set(Coach.newBests(in: session, allSets: data.sets).map { $0.exercise })
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(lifts, id: \.name) { lift in
                OneDivider()
                liftRow(lift, isBest: bests.contains(lift.name))
            }
            OneDivider()
            calories
        }
        .padding(.top, 4)
    }

    private func liftRow(_ lift: Lift, isBest: Bool) -> some View {
        HStack(spacing: 11) {
            Image(systemName: isBest ? "trophy.fill" : "dumbbell")
                .font(.daily(size: 15, weight: .semibold))
                .frame(width: 24)
                .accessibilityLabel(isBest ? "Your best yet" : "")
                .accessibilityHidden(!isBest)
            Text(lift.name).font(.daily(size: 17))
            Spacer(minLength: 6)
            Text(lift.sets).font(.daily(size: 17, weight: .bold)).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }

    /// An estimate you can change.
    private var calories: some View {
        HStack(spacing: 11) {
            Image(systemName: "flame.fill")
                .font(.daily(size: 15, weight: .semibold))
                .frame(width: 24)
                .accessibilityHidden(true)
            Text("Calories, about").font(.daily(size: 17))
            Spacer(minLength: 6)
            TextField("0", value: Binding(
                get: { session.caloriesBurned ?? 0 },
                set: { session.caloriesBurned = $0 }
            ), format: .number)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .font(.daily(size: 17, weight: .bold))
            .tint(Palette.heroOn)
            .frame(width: 90)
            .frame(minHeight: 44)
            .accessibilityLabel("Calories burned")
        }
    }

    // MARK: Save and share

    @ViewBuilder
    private var health: some View {
        if Health.isAvailable {
            if session.healthSavedAt == nil {
                OneQuietButton("Save to Health") { saveToHealth() }
            } else {
                Text("Saved to Health")
                    .font(.daily(size: 15, weight: .bold))
                    .opacity(0.75)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
        }
    }

    private func saveToHealth() {
        endTyping()
        Task {
            var allowed = Health.canSaveWorkouts
            if !allowed { allowed = await Health.requestWorkoutAccess() }
            guard allowed else {
                toast = OneToast("Health is off for Daily. You can turn it on in the Health app.")
                return
            }
            guard session.healthSavedAt == nil, let workout = HealthWorkout(session: session) else { return }
            session.healthSavedAt = Date()
            if !(await Health.save(workout)) {
                session.healthSavedAt = nil
                toast = OneToast("That didn’t save. Try again in a moment.")
            }
        }
    }

    private func share(_ lifts: [Lift]) -> some View {
        let text = OneTrain.shareText(name: session.templateName, minutes: session.activeMinutes,
                                      lifts: lifts.map { (name: $0.name, sets: $0.sets) }, cardio: cardio)
        return ShareLink(item: text) {
            Text("Share")
                .font(.daily(size: 15, weight: .bold))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Words the Train tab and the finished page share.
enum OneTrainWords {
    /// "Eat next: cottage cheese", or nil when every meal is done.
    static func eatNext(_ data: OneData) -> String? {
        let items = data.items(on: data.now)
        guard let meal = OneTrain.nextMeal(at: data.now, items: items) else { return nil }
        return "Eat next: " + OneTrain.inSentence(name(of: meal, data))
    }

    /// The dish, or the meal's own name when you're eating out.
    static func name(of meal: OneThing.Item, _ data: OneData) -> String {
        guard let slot = OneThing.mealSlot(of: meal.id), data.plan(slot, on: data.now)?.isEatingOut == true else { return meal.title }
        return slot.title
    }
}

#endif
