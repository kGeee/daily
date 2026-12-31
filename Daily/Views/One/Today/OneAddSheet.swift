#if os(iOS)
import SwiftUI
import SwiftData

/// The + : type it, say it, snap it, or tap one.
struct OneAddSheet: View {
    /// What the last Add did, with a way back.
    private struct Added {
        var lines: [OneAdd.Part]
        var undo: [() -> Void]
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(OneShell.self) private var shell: OneShell?
    @Query private var water: [WaterEntry]
    @AppStorage(OneThing.photoKey) private var showPhoto = false

    /// Holds the text too, so talking and typing fill the same box.
    @StateObject private var speech = SpeechRecognizer()
    @State private var known = OneAdd.Known()
    /// Parts you took out, by their words.
    @State private var removed: Set<String> = []
    @State private var added: Added?
    /// Cardio logged here goes to Apple Health once the sheet closes, so Undo comes first.
    @State private var finished: [WorkoutSession] = []
    @State private var toast: OneToast?
    @State private var swapping: MealSlot?
    @State private var logDraft: LogDraft?
    @State private var draftAfterSwap: LogDraft?
    @State private var leftovers: LeftoversDraft?
    @State private var checkingIn = false
    @State private var planningByVoice = false
    /// Planning by voice needs AI.
    @State private var canPlan = Keychain.hasKey
    @FocusState private var typing: Bool

    var body: some View {
        OneScope { data in content(data) }
            .background(Palette.bg.ignoresSafeArea())
            .oneToast($toast)
            .presentationDetents([.fraction(0.72), .large])
            .onDisappear {
                speech.stop()
                for session in finished { WorkoutHealthSaver.saveIfNeeded(session) }
                finished = []
            }
            .sheet(item: $swapping, onDismiss: {
                logDraft = draftAfterSwap
                draftAfterSwap = nil
            }) { slot in
                SwapMealSheet(slot: slot, day: Date()) { draftAfterSwap = LogDraft(slot: slot, source: .cooked) }
            }
            .sheet(item: $logDraft) { draft in LogMealSheet(draft: draft) }
            .sheet(item: $leftovers) { draft in
                LeftoversSheet(draft: draft, day: Date()).presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $checkingIn) { CheckInSheet() }
            .sheet(isPresented: $planningByVoice) { VoicePlanSheet(day: Date()) }
    }

    private func content(_ data: OneData) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let added {
                    addedView(added)
                } else {
                    asking(data)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { known = Self.library(data) }
    }

    @ViewBuilder
    private func asking(_ data: OneData) -> some View {
        let parts = understood(now: data.now)
        OneSheetHeader("What’s up?")
        box(parts, data)
        if let message = speech.errorText { OneNote(message) }
        if !parts.isEmpty { cards(parts, data) }
        taps(data)
        if canPlan {
            OneQuietButton("Plan a whole day by voice") {
                speech.stop()
                planningByVoice = true
            }
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: The box

    private func understood(now: Date) -> [OneAdd.Part] {
        OneAdd.parts(speech.transcript, known: known, now: now).filter { !removed.contains($0.raw) }
    }

    private func box(_ parts: [OneAdd.Part], _ data: OneData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("", text: $speech.transcript,
                      prompt: Text("Chicken bowl and a 20 min run").foregroundStyle(Palette.muted), axis: .vertical)
                .font(.daily(size: 21, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2...6)
                .focused($typing)
                .accessibilityLabel("What did you eat or do, or what’s coming up?")
                .onChange(of: speech.transcript) { _, text in
                    if text.isEmpty { removed = [] }
                }
            HStack(spacing: 8) {
                round(speech.isListening ? "stop.fill" : "mic", label: speech.isListening ? "Stop listening" : "Say it",
                      isOn: speech.isListening) {
                    typing = false
                    speech.toggle()
                }
                round("camera", label: "Log a meal with a photo", isOn: false) {
                    speech.stop()
                    logDraft = LogDraft(slot: .suggested(), source: .cooked)
                }
                Spacer(minLength: 8)
                Button("Add") { add(parts, data) }
                    .buttonStyle(SpotPillStyle(fill: Palette.ink, ink: Palette.bg))
                    .disabled(parts.isEmpty)
                    .opacity(parts.isEmpty ? 0.4 : 1)
            }
        }
        .padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func round(_ symbol: String, label: String, isOn: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.daily(size: 17, weight: .semibold))
                .foregroundStyle(isOn ? Palette.onAccent : Palette.ink)
                .frame(width: 44, height: 44)
                .background(isOn ? Palette.danger : Palette.circle, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: What it understood

    private func cards(_ parts: [OneAdd.Part], _ data: OneData) -> some View {
        VStack(spacing: 8) {
            ForEach(parts) { part in
                OneAddCard(part: part, now: data.now) { removed.insert(part.raw) }
            }
        }
    }

    private static func library(_ data: OneData) -> OneAdd.Known {
        let recipes: [OneAdd.Food] = data.recipes.map { recipe in
            let n = recipe.nutrition(for: recipe.unitsPerMeal)
            return OneAdd.Food(name: recipe.name, calories: n.calories, protein: n.protein, carbs: n.carbs, fat: n.fat)
        }
        let logged: [OneAdd.Food] = data.food.reversed().map { entry in
            OneAdd.Food(name: entry.name, calories: entry.calories, protein: entry.protein, carbs: entry.carbs, fat: entry.fat)
        }
        return OneAdd.Known(recipes: recipes, logged: logged, workouts: data.templates.filter { !$0.isCardio }.map(\.name),
                            nextWorkout: nextLift(data))
    }

    /// Lifting workouts only, so a run logged today doesn't change whose turn it is.
    private static func lifts(_ data: OneData) -> [WorkoutSession] {
        let names = Set(data.templates.filter { !$0.isCardio }.map(\.name))
        return data.sessions.filter { names.contains($0.templateName) }
    }

    private static func nextLift(_ data: OneData) -> String? {
        WorkoutTemplate.nextName(templates: data.templates, sessions: lifts(data))
    }

    // MARK: Adding

    /// Logs every part. A workout starts at the end and takes you to it.
    private func add(_ parts: [OneAdd.Part], _ data: OneData) {
        speech.stop()
        typing = false
        var undo: [() -> Void] = []
        var workout: String?
        for part in parts {
            switch part.kind {
            case .food(let food, let slot, let date): undo.append(log(food, slot: slot, at: date, data))
            case .cardio(let cardio, let date): undo.append(log(cardio, title: part.title, at: date, data))
            case .water(let ounces): undo.append(pour(ounces))
            case .event(let event): undo.append(plan(event, title: part.title))
            case .workout(let name): workout = name
            }
        }
        if let workout {
            startWorkout(named: workout, data)
            return
        }
        guard !undo.isEmpty else { return }
        withAnimation(.snappy) { added = Added(lines: parts, undo: undo) }
    }

    private func log(_ food: OneAdd.Food, slot: MealSlot?, at date: Date?, _ data: OneData) -> () -> Void {
        var planned: [MealSlot: String] = [:]
        for slot in MealSlot.allCases where data.isPlanned(slot, on: data.now) && data.logged(slot, on: data.now).isEmpty {
            planned[slot] = data.mealTitle(slot, on: data.now)
        }
        let time = date ?? Date()
        let entry = FoodEntry(date: time, slot: OneAdd.slot(said: slot, dish: food.name, at: time, planned: planned),
                              name: food.name, source: .cooked, calories: food.calories, protein: food.protein,
                              carbs: food.carbs, fat: food.fat)
        context.insert(entry)
        return { context.delete(entry) }
    }

    /// A finished workout with only cardio in it, like one from the Cardio template.
    private func log(_ cardio: OneAdd.Cardio, title: String, at date: Date?, _ data: OneData) -> () -> Void {
        let length = Double((cardio.minutes ?? 0) * 60)
        let now = Date()
        let end = min(date.map { $0.addingTimeInterval(length) } ?? now, now)
        let session = WorkoutSession(templateName: data.templates.first { $0.isCardio }?.name ?? "Cardio", exercises: [])
        context.insert(session)
        session.date = end.addingTimeInterval(-length)
        session.cardioKindRaw = cardio.kind.rawValue
        session.cardioMinutes = cardio.minutes ?? 0
        session.cardioNote = title
        session.finish(at: end)
        if let calories = OneAdd.calories(cardio, bodyLb: Burn.bodyWeightLb) { session.caloriesBurned = calories }
        try? context.save()
        if length > 0 { finished.append(session) }
        return {
            finished.removeAll { $0 === session }
            context.delete(session)
        }
    }

    private func pour(_ ounces: Int) -> () -> Void {
        let entry = WaterEntry(ounces: ounces)
        context.insert(entry)
        return { context.delete(entry) }
    }

    private func plan(_ event: OneAdd.Event, title: String) -> () -> Void {
        let created = CustomEvent(title: title, start: event.start, durationMinutes: event.minutes,
                                  kind: event.kind, repeats: event.repeats, remind: true)
        context.insert(created)
        return { context.delete(created) }
    }

    private func startWorkout(named name: String, _ data: OneData) {
        if data.openSession == nil, let template = data.template(named: name) {
            WorkoutStarter.start(template, allSets: data.sets, context: context)
        }
        shell?.tab = .gym
        dismiss()
    }

    /// Says what was added, then closes by itself. Undo brings the words back.
    @ViewBuilder
    private func addedView(_ done: Added) -> some View {
        OneSheetHeader("Added")
        VStack(spacing: 8) {
            ForEach(done.lines) { part in OneAddCard(part: part, now: Date(), onRemove: nil) }
        }
        Button("Done") { dismiss() }
            .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
            .padding(.top, 6)
        OneQuietButton("Undo") {
            for back in done.undo.reversed() { back() }
            withAnimation(.snappy) { added = nil }
        }
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity)
        .task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { dismiss() }
        }
    }

    // MARK: Or tap one

    private func taps(_ data: OneData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            OneLabel("Or tap one").padding(.bottom, 6)
            workoutTap(data)
            mealTap(data)
            waterTap(data.now)
            if showPhoto {
                tap("Today’s photo", detail: "A photo and a line", lead: { OneIcon("camera", color: Palette.ink, tint: Palette.card) }) {
                    checkingIn = true
                }
            }
        }
        .padding(.top, 4)
    }

    private func tap<Lead: View>(_ title: String, detail: String, @ViewBuilder lead: () -> Lead,
                                 run: @escaping () -> Void) -> some View {
        let picture = lead()
        return VStack(spacing: 0) {
            OneDivider()
            Button(action: run) {
                OneRow(title, detail: detail, lead: { picture.frame(width: 44) }, trail: {
                    Image(systemName: "plus").font(.daily(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                })
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func workoutTap(_ data: OneData) -> some View {
        if let open = data.openSession {
            tap("Back to your workout", detail: open.templateName, lead: { workoutIcon }) {
                NotificationCenter.default.post(name: .oneOpenWorkout, object: nil)
                shell?.tab = .gym
                dismiss()
            }
        } else if !Self.lifts(data).contains(where: { Calendar.current.isDate($0.date, inSameDayAs: data.now) }),
                  let name = Self.nextLift(data) {
            let planned = data.items(on: data.now).first { $0.kind == .workout }
            tap("Start " + name.lowercased(), detail: planned.map { "Planned for " + time($0.start) } ?? "Next in line",
                lead: { workoutIcon }) {
                startWorkout(named: name, data)
            }
        }
    }

    private var workoutIcon: some View { OneIcon("dumbbell.fill", color: Palette.gymText, tint: Palette.gymTint) }

    /// The next meal you haven't logged.
    @ViewBuilder
    private func mealTap(_ data: OneData) -> some View {
        let next = data.items(on: data.now).first { $0.kind == .meal && !$0.done && OneThing.lapses($0) > data.now }
        if let next, let slot = OneThing.mealSlot(of: next.id) {
            if data.isPlanned(slot, on: data.now) {
                tap(next.title, detail: slot.title + ", planned", lead: { OneDish(name: next.title, size: 42) }) { eat(slot, data) }
            } else {
                tap(slot.title, detail: "See what you can make",
                    lead: { OneIcon("fork.knife", color: Palette.foodText, tint: Palette.foodTint) }) { eat(slot, data) }
            }
        }
    }

    private func eat(_ slot: MealSlot, _ data: OneData) {
        switch MealLog.eat(slot, on: data.now, data: data, context: context) {
        case .logged(let text, let undo): toast = OneToast(text, undo: undo)
        case .leftovers(let draft): leftovers = draft
        case .eatingOut(let draft): logDraft = draft
        case .nothingPlanned: swapping = slot
        }
    }

    private func waterTap(_ now: Date) -> some View {
        let ounces = water.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.reduce(0) { $0 + $1.ounces }
        return tap("8 oz of water", detail: "\(ounces) so far today",
                   lead: { OneIcon("drop", color: Palette.waterText, tint: Palette.waterTint) }) {
            toast = OneToast("8 oz of water added", undo: pour(8))
        }
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// One thing it understood, tinted by what it is.
private struct OneAddCard: View {
    let part: OneAdd.Part
    let now: Date
    /// Nil once it's added.
    let onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.daily(size: 17, weight: .semibold)).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(part.title).font(.daily(size: 17, weight: .bold))
                Text(OneAdd.detail(part, now: now)).font(.daily(size: 15))
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.daily(size: 13, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Leave out " + part.title)
            } else {
                Image(systemName: "checkmark").font(.daily(size: 15, weight: .bold)).frame(width: 44)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(color)
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .background(tint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var symbol: String {
        switch part.kind {
        case .food: return "fork.knife"
        case .cardio, .workout: return "dumbbell.fill"
        case .water: return "drop"
        case .event: return "calendar"
        }
    }

    private var color: Color {
        switch part.kind {
        case .food: return Palette.foodText
        case .cardio, .workout: return Palette.gymText
        case .water: return Palette.waterText
        case .event: return Palette.general
        }
    }

    private var tint: Color {
        switch part.kind {
        case .food: return Palette.foodTint
        case .cardio, .workout: return Palette.gymTint
        case .water: return Palette.waterTint
        case .event: return Palette.generalTint
        }
    }
}
#endif
