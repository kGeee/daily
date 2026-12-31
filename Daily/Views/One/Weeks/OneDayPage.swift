#if os(iOS)
import SwiftUI
import SwiftData

/// Any one day: what's planned if it's today or ahead, how it went if it's past.
struct OneDayPage: View {
    let day: Date

    init(day: Date) {
        self.day = day
    }

    var body: some View {
        OneScope { data in
            if Calendar.current.startOfDay(for: day) < Calendar.current.startOfDay(for: data.now) {
                OnePastDay(day: day, data: data)
            } else {
                OneDayAhead(day: day, data: data)
            }
        }
    }

    static func title(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

// MARK: - Today and later

private struct OneDayAhead: View {
    let day: Date
    let data: OneData

    @State private var adding = false
    @State private var editing: CustomEvent?
    @State private var stepEdit: StepDayEdit?
    @State private var swapping: MealSlot?
    /// "Log something else" in the swap list: opens once that sheet has closed.
    @State private var other: MealSlot?
    @State private var logDraft: LogDraft?
    @State private var naming: MealSlot?

    init(day: Date, data: OneData) {
        self.day = day
        self.data = data
    }

    var body: some View {
        let items: [OneThing.Item] = data.items(on: day).filter { $0.kind != .quiet }
        let blocks = data.blocks(on: day)
        let workout = items.first { $0.kind == .workout }
        OnePage(OneDayPage.title(day)) {
            allDay
            OneCard {
                ForEach(items) { item in
                    row(item, block: blocks.first { $0.id == item.id }, workoutEnd: workout?.end)
                }
            }
            pills(workout, block: blocks.first { $0.id == workout?.id })
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New event")
            }
        }
        .sheet(isPresented: $adding) { EventEditor(event: nil, defaultDay: day) }
        .sheet(item: $editing) { event in EventEditor(event: event, defaultDay: day) }
        .sheet(item: $stepEdit) { edit in StepDayEditor(edit: edit) }
        .sheet(item: $swapping, onDismiss: openOther) { slot in
            SwapMealSheet(slot: slot, day: day) { other = slot }
        }
        .sheet(item: $logDraft) { draft in LogMealSheet(draft: draft) }
        .sheet(item: $naming) { slot in OneNameMealSheet(slot: slot, day: day) }
    }

    /// Today you can log what you're having instead; for a later day you write down what you'll have.
    private func openOther() {
        guard let slot = other else { return }
        other = nil
        if Calendar.current.isDate(day, inSameDayAs: data.now) {
            logDraft = LogDraft(slot: slot, source: .cooked)
        } else {
            naming = slot
        }
    }

    @ViewBuilder
    private var allDay: some View {
        let titles: [String] = CalendarSync.shared.allDay(on: day)
        if !titles.isEmpty { OneNote("All day: " + titles.joined(separator: ", ")) }
    }

    // MARK: Rows

    private func row(_ item: OneThing.Item, block: TimelineBlock?, workoutEnd: Date?) -> some View {
        Button { open(item, block: block) } label: {
            OneRow(item.title, detail: detail(item, block: block, workoutEnd: workoutEnd),
                   lead: { lead(item) },
                   trail: { trail(item) })
        }
        .buttonStyle(.plain)
        .accessibilityValue(item.done ? "Done" : "")
    }

    private func lead(_ item: OneThing.Item) -> some View {
        HStack(spacing: 10) {
            Text(OneWeeks.time(item.start))
                .font(.daily(size: 14, weight: .bold))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 60, alignment: .trailing)
            icon(item)
        }
    }

    private func icon(_ item: OneThing.Item) -> OneIcon {
        switch item.kind {
        case .meal: return OneIcon("fork.knife", color: Palette.foodText, tint: Palette.foodTint)
        case .workout: return OneIcon(item.symbol, color: Palette.gymText, tint: Palette.gymTint)
        case .ride: return OneIcon(item.symbol, color: Palette.commuteText, tint: Palette.commuteTint)
        case .event: return OneIcon(item.symbol, color: Palette.general, tint: Palette.generalTint)
        case .work, .quiet: return OneIcon(item.symbol)
        }
    }

    @ViewBuilder
    private func trail(_ item: OneThing.Item) -> some View {
        if item.done {
            OneCheck(on: true)
        } else {
            OneChevron()
        }
    }

    private func detail(_ item: OneThing.Item, block: TimelineBlock?, workoutEnd: Date?) -> String {
        var planned = false
        var protein: Int?
        if let slot = OneThing.mealSlot(of: item.id) {
            let had = data.logged(slot, on: day)
            planned = data.isPlanned(slot, on: day) || !had.isEmpty
            protein = data.protein(of: item.title) ?? had.first?.protein
        }
        let lifts = item.kind == .workout ? data.template(named: item.title)?.exercises.count ?? 0 : 0
        return OneWeeks.detail(for: item, planned: planned, protein: protein, lifts: lifts,
                               workoutEnd: workoutEnd, hasEnd: block?.end != nil)
    }

    private func open(_ item: OneThing.Item, block: TimelineBlock?) {
        if item.kind == .meal {
            swapping = OneThing.mealSlot(of: item.id)
            return
        }
        guard let block else { return }
        if let id = block.eventID {
            editing = data.events.first { $0.id == id }
        } else if block.calendarTitle != nil {
            Platform.openCalendar(at: block.start)
        } else {
            stepEdit = StepDayEdit(block: block, day: day)
        }
    }

    // MARK: The two usual changes

    private func pills(_ workout: OneThing.Item?, block: TimelineBlock?) -> some View {
        HStack(spacing: 8) {
            if let workout, let block, !workout.done {
                Button { stepEdit = StepDayEdit(block: block, day: day) } label: {
                    Text("Move " + workout.title.lowercased()).lineLimit(1)
                }
            }
            Button { swapping = .dinner } label: {
                Text(data.isPlanned(.dinner, on: day) ? "Change dinner" : "Pick a dinner").lineLimit(1)
            }
        }
        .buttonStyle(SpotPillStyle(fill: Palette.card, ink: Palette.ink))
    }
}

// MARK: - Past

private struct OnePastDay: View {
    let day: Date
    let data: OneData

    @Query(sort: \JournalEntry.date, order: .reverse) private var journal: [JournalEntry]
    @State private var steps: Int?
    @State private var editing: JournalEntry?

    init(day: Date, data: OneData) {
        self.day = day
        self.data = data
    }

    private var entries: [JournalEntry] {
        journal.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
    }

    private var workouts: [OneWorkout] {
        data.sessions
            .filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
            .compactMap { OneWorkout($0) }
            .sorted { $0.date < $1.date }
    }

    var body: some View {
        let moment = OneMoment.of(entries: entries, meals: data.eaten(on: day))
        let had = data.logged(.dinner, on: day).first
        let dinner = OneWeeks.dinner(had: had, plan: data.plan(.dinner, on: day))
        let facts = OneWeeks.facts(workouts: workouts, protein: data.proteinEaten(on: day),
                                   calories: data.caloriesEaten(on: day), dinner: dinner,
                                   dinnerLogged: had != nil, steps: steps)
        OnePage(OneDayPage.title(day)) {
            picture(moment, dish: dinner.dish)
            caption(moment)
            if !facts.isEmpty { list(facts) }
            if facts.isEmpty, moment.photo == nil, moment.caption.isEmpty {
                OneNote("Nothing saved for this day.")
            }
        }
        .task(id: day) {
            if Health.isEnabled { steps = await Health.steps(on: day) }
        }
        .sheet(item: $editing) { entry in CheckInSheet(entry: entry) }
    }

    @ViewBuilder
    private func picture(_ moment: OneMoment, dish: String?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        if let photo = moment.photo {
            let image = Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 300)
                .overlay { PhotoThumbnail(data: photo, maxPixel: 1200) }
                .clipShape(shape)
                .contentShape(shape)
            if let entry = moment.entry, entry.photo != nil {
                Button { editing = entry } label: { image }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo from this day")
                    .accessibilityHint("Opens it to change or share")
            } else {
                image.accessibilityLabel("Photo of a meal")
            }
        } else if let dish {
            OneDish(name: dish, size: 210)
                .frame(maxWidth: .infinity)
                .frame(height: 300)
                .background(Palette.foodTint, in: shape)
        }
    }

    @ViewBuilder
    private func caption(_ moment: OneMoment) -> some View {
        if !moment.caption.isEmpty {
            Text(moment.caption)
                .font(.daily(size: 23, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func list(_ facts: [OneWeeks.Fact]) -> some View {
        OneCard {
            ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                if index > 0 { OneDivider() }
                OneRow(fact.title, detail: fact.detail, lead: { icon(fact) }, trail: { EmptyView() })
            }
        }
    }

    @ViewBuilder
    private func icon(_ fact: OneWeeks.Fact) -> some View {
        switch fact.kind {
        case .workout: OneIcon("dumbbell.fill", color: Palette.gymText, tint: Palette.gymTint)
        case .food: OneIcon("fork.knife", color: Palette.foodText, tint: Palette.foodTint)
        case .dinner: OneDish(name: fact.title, size: 38)
        case .steps: OneIcon("figure.walk", color: Palette.gymText, tint: Palette.gymTint)
        }
    }
}
#endif
