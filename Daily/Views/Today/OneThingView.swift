#if os(iOS)
import SwiftUI
import SwiftData

/// Today as one thing at a time: the next meal, workout, ride or meeting fills the page.
/// Tapping the thin line opens the whole day.
struct OneThingView: View {
    let planner: DayPlanner
    let now: Date
    let onOpenDay: () -> Void
    let onWeek: () -> Void
    let onMonth: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.openTab) private var openTab
    @Query private var plans: [MealPlan]
    @Query private var checks: [BlockCheck]
    @Query private var events: [CustomEvent]
    @Query private var food: [FoodEntry]
    @Query private var water: [WaterEntry]
    @Query(sort: \Recipe.createdAt) private var recipes: [Recipe]
    @Query private var stock: [FridgeItem]
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query private var allSets: [SetLog]
    @AppStorage(OneThing.commuteKey) private var showCommute = true
    @AppStorage(OneThing.waterKey) private var showWater = false

    @State private var swapping: MealSlot?
    @State private var logDraft: LogDraft?
    /// "Log something else" in the swap list: opens once that sheet has closed.
    @State private var draftAfterSwap: LogDraft?
    @State private var leftovers: LeftoversDraft?
    @State private var stepEdit: StepDayEdit?
    @State private var showCommutePage = false
    @State private var showGym = false
    @State private var toast: Toast?

    /// A short confirmation with a way back.
    private struct Toast: Identifiable {
        let id = UUID()
        var text: String
        var undo: () -> Void
    }

    private var dayKey: String { DayKey.of(now) }

    var body: some View {
        let _ = CalendarSync.shared.revision   // redraw when the calendar changes
        let blocks = planner.blocks(for: now, lunchNote: nil, dinnerNote: nil, events: events, calendar: true)
        let items = blocks.map { item(for: $0) }
        let spot = OneThing.spot(at: now, items: items)
        let fill = color(for: spot.big)

        NavigationStack {
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        thinLine(spot.line)
                        Spacer(minLength: 12)
                        picture(spot, items: items, fill: fill)
                            .frame(maxWidth: .infinity)
                            .frame(height: min(max(geo.size.height * 0.36, 170), 280))
                        Spacer(minLength: 12)
                        words(spot)
                        actions(spot, blocks: blocks)
                        if showCommute, !isRiding(spot.big) { ticket(items: items) }
                        if showWater { waterRow }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                    .frame(minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .foregroundStyle(Palette.heroOn)
            .background(fill.ignoresSafeArea())
            .overlay(alignment: .bottom) { toastView }
            .inlineNavigationTitle()
            .toolbarBackground(fill, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(Palette.card, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text(now.formatted(.dateTime.weekday(.wide)))
                        .font(.daily(size: 26, weight: .heavy))
                        .foregroundStyle(Palette.heroOn)
                        .fixedSize()
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .topBarTrailing) { zoom }
            }
        }
        .animation(.snappy, value: spot)
        .sheet(item: $swapping, onDismiss: {
            logDraft = draftAfterSwap
            draftAfterSwap = nil
        }) { slot in
            SwapMealSheet(slot: slot, day: now) { draftAfterSwap = LogDraft(slot: slot, source: .cooked) }
        }
        .sheet(item: $logDraft) { draft in LogMealSheet(draft: draft) }
        .sheet(item: $leftovers) { draft in
            LeftoversSheet(draft: draft, day: now).presentationDetents([.medium, .large])
        }
        .sheet(item: $stepEdit) { edit in StepDayEditor(edit: edit) }
        .sheet(isPresented: $showCommutePage) { CommuteView() }
        .sheet(isPresented: $showGym) { GymView() }
    }

    // MARK: What's on the page

    private func item(for block: TimelineBlock) -> OneThing.Item {
        let checked = checks.contains { $0.dayKey == dayKey && $0.blockID == block.id }
        if let slot = OneThing.mealSlot(of: block.id) {
            let logged = food.contains { $0.slot == slot && Calendar.current.isDate($0.date, inSameDayAs: now) }
            return OneThing.item(from: block, title: mealTitle(slot), done: checked || logged)
        }
        if OneThing.kind(of: block) == .workout {
            let trained = todaysSession?.finishedAt != nil
            return OneThing.item(from: block, title: workoutName ?? block.title, done: checked || trained)
        }
        return OneThing.item(from: block, done: checked)
    }

    private func color(for big: OneThing.Big) -> Color {
        switch big {
        case .task(let item): return item.kind == .meal ? Palette.spotFood : Palette.spotGym
        case .on(let item):
            switch item.kind {
            case .event: return Palette.spotEvent
            case .ride: return Palette.spotRide
            default: return Palette.spotQuiet
            }
        case .free, .dayDone: return Palette.spotQuiet
        }
    }

    private func isRiding(_ big: OneThing.Big) -> Bool {
        if case .on(let item) = big { return item.kind == .ride }
        return false
    }

    /// Day, Week and Month: how far out you're looking.
    private var zoom: some View {
        HStack(spacing: 0) {
            zoomButton("Day", on: true) {}
            zoomButton("Week", on: false, action: onWeek)
            zoomButton("Month", on: false, action: onMonth)
        }
        .padding(3)
        .background(Palette.scrim.opacity(0.18), in: Capsule())
        .fixedSize()
    }

    private func zoomButton(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.daily(size: 14, weight: .bold))
                .foregroundStyle(Palette.heroOn)
                .padding(.horizontal, 10)
                .frame(minHeight: 36)
                .background(Palette.heroOn.opacity(on ? 0.2 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Thin line

    private func thinLine(_ line: OneThing.Line?) -> some View {
        HStack(spacing: 8) {
            Button(action: onOpenDay) {
                HStack(spacing: 11) {
                    lineText(line)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens your whole day")
            if case .waiting(let item) = line {
                Button(item.kind == .meal ? "Ate it" : "Start") { act(on: item) }
                    .buttonStyle(SpotPillStyle())
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .background(Palette.scrim.opacity(0.17), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.top, 8)
    }

    @ViewBuilder
    private func lineText(_ line: OneThing.Line?) -> some View {
        switch line {
        case .now(let item):
            lineLabel("Now", item.title, symbol: item.symbol)
            Spacer(minLength: 4)
            lineCountdown(to: item.end)
        case .free(let until):
            lineLabel("Now", "free", symbol: "sun.max")
            Spacer(minLength: 4)
            if let until { lineCountdown(to: until) }
        case .next(let item):
            lineLabel("Next", item.title, symbol: item.symbol)
            Spacer(minLength: 4)
            Text(time(item.start)).font(.daily(size: 15, weight: .bold))
        case .waiting(let item):
            lineLabel("Waiting", item.title, symbol: item.symbol)
        case nil:
            lineLabel("Today", "see the whole day", symbol: "list.bullet")
        }
    }

    private func lineLabel(_ label: String, _ title: String, symbol: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.daily(size: 16, weight: .semibold))
            (Text(label + ": ").font(.daily(size: 15, weight: .bold)) + Text(title).font(.daily(size: 15)))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func lineCountdown(to end: Date) -> some View {
        if end > now {
            HStack(spacing: 4) {
                Text(timerInterval: now...end, countsDown: true).monospacedDigit()
                Text("left")
            }
            .font(.daily(size: 15, weight: .bold))
            .fixedSize()
        }
    }

    // MARK: Big spot

    @ViewBuilder
    private func picture(_ spot: OneThing.Spot, items: [OneThing.Item], fill: Color) -> some View {
        switch spot.big {
        case .task(let item) where item.kind == .meal:
            DishPicture(name: Leftovers.dish(from: item.title))
        case .task:
            Image(SpotArt.lift(for: workoutName ?? "", firstExercise: workoutTemplate?.exercises.first))
                .resizable().scaledToFit().accessibilityHidden(true)
        case .on(let item):
            DaySlices(now: sliceIndex(items), symbol: item.symbol, fill: fill)
        case .free:
            DaySlices(now: sliceIndex(items), symbol: "sun.max.fill", fill: fill)
        case .dayDone:
            DaySlices(now: 6, symbol: "checkmark", fill: fill)
        }
    }

    private func sliceIndex(_ items: [OneThing.Item]) -> Int {
        let workout = items.first { $0.kind == .workout }.map { (start: $0.start, end: $0.end) }
        let work = items.first { $0.kind == .work }?.start ?? MySchedule.workStart.on(now)
        return min(OneThing.slice(at: now, workStart: work, lunch: MySchedule.lunch.on(now),
                                  dinner: MySchedule.dinner.on(now), workout: workout, finished: false), 5)
    }

    @ViewBuilder
    private func words(_ spot: OneThing.Spot) -> some View {
        switch spot.big {
        case .task(let item):
            headline(item.title)
            why(item.kind == .meal ? mealWhy(item) : workoutWhy(item))
        case .on(let item):
            headline(item.kind == .work ? "Working" : item.title)
            why("Until " + time(item.end) + (spot.waiting.map { ", then " + $0.title } ?? ""))
            countdown(to: item.end)
        case .free(let until):
            headline("Free")
            if let until {
                why("Until " + time(until))
                countdown(to: until)
            }
        case .dayDone:
            headline("That’s the day")
            why(dayDoneWhy)
        }
    }

    private func headline(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 46, weight: .bold))
            .tracking(-1.6)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func why(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 17))
            .opacity(0.92)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
            .padding(.bottom, 14)
    }

    @ViewBuilder
    private func countdown(to end: Date) -> some View {
        if end > now {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(timerInterval: now...end, countsDown: true)
                    .font(.daily(size: 46, weight: .bold).monospacedDigit())
                    .tracking(-1.6)
                    .fixedSize()
                Text("left").font(.daily(size: 19))
            }
            .padding(.top, -10)
            .padding(.bottom, 14)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ spot: OneThing.Spot, blocks: [TimelineBlock]) -> some View {
        if case .task(let item) = spot.big {
            Button(mainLabel(item)) { act(on: item) }
                .buttonStyle(SpotButtonStyle())
            HStack(spacing: 4) {
                if let slot = OneThing.mealSlot(of: item.id) {
                    if plan(for: slot) != nil { quietButton("Swap") { swapping = slot } }
                    quietButton("Something else") { logDraft = LogDraft(slot: slot, source: .cooked) }
                    quietButton("Skip") { skip(item) }
                } else if let block = blocks.first(where: { $0.id == item.id }) {
                    quietButton("Change time") { stepEdit = StepDayEdit(block: block, day: now) }
                    quietButton("Rest today") { restToday(block) }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
            .padding(.bottom, 8)
        }
    }

    private func quietButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.daily(size: 15, weight: .bold))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func mainLabel(_ item: OneThing.Item) -> String {
        guard let slot = OneThing.mealSlot(of: item.id) else {
            if openSession != nil { return "Back to your workout" }
            return workoutName.map { "Start " + $0.lowercased() } ?? "Start training"
        }
        guard let plan = self.plan(for: slot) else { return "See what you can make" }
        return plan.isEatingOut ? "Log it" : "Ate it"
    }

    private func act(on item: OneThing.Item) {
        if let slot = OneThing.mealSlot(of: item.id) {
            ate(slot, item)
        } else {
            startWorkout()
        }
    }

    private func check(_ id: String) -> BlockCheck? {
        guard !checks.contains(where: { $0.dayKey == dayKey && $0.blockID == id }) else { return nil }
        let new = BlockCheck(dayKey: dayKey, blockID: id)
        context.insert(new)
        return new
    }

    private func show(_ text: String, undo: @escaping () -> Void) {
        let new = Toast(text: text, undo: undo)
        withAnimation(.snappy) { toast = new }
        Task {
            try? await Task.sleep(for: .seconds(5))
            if toast?.id == new.id { withAnimation(.snappy) { toast = nil } }
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            HStack(spacing: 12) {
                Text(toast.text).font(.daily(size: 15, weight: .bold)).lineLimit(2)
                Spacer(minLength: 0)
                Button("Undo") {
                    toast.undo()
                    withAnimation(.snappy) { self.toast = nil }
                }
                .buttonStyle(SpotPillStyle(fill: Palette.heroOn.opacity(0.16), ink: Palette.heroOn))
            }
            .foregroundStyle(Palette.heroOn)
            .padding(.horizontal, 18)
            .frame(minHeight: 54)
            .background(Palette.spotButtonInk, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: Food

    private func plan(for slot: MealSlot) -> MealPlan? {
        plans.first { $0.dayKey == dayKey && $0.slot == slot }
    }

    private func mealTitle(_ slot: MealSlot) -> String {
        guard let plan = self.plan(for: slot) else { return slot.title }
        return plan.isEatingOut ? "Eating out" : plan.title
    }

    private func recipe(for title: String) -> Recipe? {
        let dish = Leftovers.dish(from: title)
        return recipes.first { $0.name == dish }
    }

    /// Servings of this dish already waiting in the kitchen.
    private func leftover(of title: String) -> FridgeItem? {
        let name = Leftovers.name(for: Leftovers.dish(from: title))
        return stock.first {
            $0.isLeftover && Fridge.status(of: $0, now: now) != .expired && ($0.name == title || $0.name == name)
        }
    }

    private var proteinToday: Int {
        food.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.compactMap(\.protein).reduce(0, +)
    }

    private func mealWhy(_ item: OneThing.Item) -> String {
        guard let slot = OneThing.mealSlot(of: item.id), let plan = self.plan(for: slot) else {
            return time(item.start) + ". Nothing planned yet."
        }
        if plan.isEatingOut { return time(item.start) + ". Log it when you’ve ordered." }
        var parts = [time(item.start)]
        if let recipe = self.recipe(for: plan.title), let protein = recipe.nutrition(for: recipe.unitsPerMeal).protein {
            parts.append("\(protein) g of protein")
            let total = proteinToday + protein
            if slot == .dinner { return parts.joined(separator: ", ") + ". That gets you to \(total) for the day." }
        }
        var text = parts.joined(separator: ", ") + "."
        if plan.title.hasPrefix(Leftovers.prefix), let useBy = leftover(of: plan.title)?.useBy {
            text += " Good until " + useBy.formatted(.dateTime.weekday(.wide)) + "."
        }
        return text
    }

    private var dayDoneWhy: String {
        let trained = todaysSession?.finishedAt != nil
        if proteinToday > 0 { return "\(proteinToday) g of protein" + (trained ? " and a workout." : ".") }
        return trained ? "You trained today." : "Nothing left to do."
    }

    /// Logs the planned meal. Leftovers in the kitchen go down by one; a dish that makes more than one
    /// meal asks how much you made and ate, and keeps the rest.
    private func ate(_ slot: MealSlot, _ item: OneThing.Item) {
        guard let plan = self.plan(for: slot) else {
            swapping = slot
            return
        }
        if plan.isEatingOut {
            logDraft = LogDraft(slot: slot, source: .out)
            return
        }
        let recipe = self.recipe(for: plan.title)
        let amount = recipe?.unitsPerMeal ?? 1
        let n = recipe?.nutrition(for: amount)
        let entry = FoodEntry(slot: slot, name: plan.title, source: .prepped,
                              calories: n?.calories, protein: n?.protein, carbs: n?.carbs, fat: n?.fat)
        context.insert(entry)
        let checked = check(item.id)

        if let kept = leftover(of: plan.title) {
            let before = kept.quantity
            let left = Leftovers.servings(in: before) - 1
            // The last serving leaves the kitchen; Undo puts an identical one back.
            let copy = FridgeItem(name: kept.name, quantity: before, place: kept.place, isLeftover: true,
                                  note: kept.note, addedAt: kept.addedAt, useBy: kept.useBy)
            if left > 0 { kept.quantity = Leftovers.quantity(left) } else { context.delete(kept) }
            show(plan.title + " logged") {
                context.delete(entry)
                if let checked { context.delete(checked) }
                if left > 0 { kept.quantity = before } else { context.insert(copy) }
            }
        } else if let recipe, recipe.mealCount > 1, !plan.title.hasPrefix(Leftovers.prefix) {
            leftovers = LeftoversDraft(entry: entry, recipe: recipe)
        } else {
            show(plan.title + " logged") {
                context.delete(entry)
                if let checked { context.delete(checked) }
            }
        }
    }

    private func skip(_ item: OneThing.Item) {
        guard let checked = check(item.id) else { return }
        show(item.title + " skipped") { context.delete(checked) }
    }

    // MARK: Training

    private var todaysSession: WorkoutSession? {
        sessions.first { Calendar.current.isDate($0.date, inSameDayAs: now) }
    }

    /// Any workout still going, even one left open yesterday.
    private var openSession: WorkoutSession? { sessions.first { $0.finishedAt == nil } }

    private var workoutName: String? {
        todaysSession?.templateName ?? WorkoutTemplate.nextName(templates: templates, sessions: sessions)
    }

    private var workoutTemplate: WorkoutTemplate? { templates.first { $0.name == workoutName } }

    private func workoutWhy(_ item: OneThing.Item) -> String {
        let minutes = Int(item.end.timeIntervalSince(item.start) / 60)
        var text = time(item.start) + ", about \(minutes) minutes."
        if let first = workoutTemplate?.exercises.first {
            text += " Start with " + first.lowercased()
            if let target = Coach.target(lastSets: GymHistory.lastSets(for: first, excluding: nil, in: allSets)),
               target.weight > 0 {
                text += " at \(Coach.format(target.weight)) × \(target.reps)"
            }
            text += "."
        }
        if proteinToday > 0 { text += " You’ve had \(proteinToday) g of protein." }
        return text
    }

    private func startWorkout() {
        if openSession == nil, let template = workoutTemplate {
            WorkoutStarter.start(template, allSets: allSets, context: context)
        }
        if !openTab(.gym) { showGym = true }
    }

    private func restToday(_ block: TimelineBlock) {
        let key = dayKey
        let before = Routines.overrides(for: key)[block.id]
        Routines.setOverride(StepOverride(skipped: true), step: block.id, dayKey: key)
        Pref.bump()
        show("Rest today") {
            Routines.setOverride(before, step: block.id, dayKey: key)
            Pref.bump()
        }
    }

    // MARK: Commute and water

    /// Your next ride: today's, or tomorrow's first once today's are done.
    @ViewBuilder
    private func ticket(items: [OneThing.Item]) -> some View {
        if let ride = OneThing.nextRide(at: now, items: items) {
            ticketButton(ride, tomorrow: false)
        } else if let ride = tomorrowsRide {
            ticketButton(ride, tomorrow: true)
        }
    }

    private var tomorrowsRide: OneThing.Item? {
        let cal = Calendar.current
        guard let day = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) else { return nil }
        return planner.blocks(for: day, lunchNote: nil, dinnerNote: nil)
            .first { $0.isDeparture }
            .map { OneThing.item(from: $0, done: false) }
    }

    private func ticketButton(_ ride: OneThing.Item, tomorrow: Bool) -> some View {
        let leaveBy = ride.leaveBy ?? ride.start
        let minutes = Int((leaveBy.timeIntervalSince(now) / 60).rounded(.up))
        let soon = !tomorrow && (0...15).contains(minutes)
        return Button {
            if !openTab(.commute) { showCommutePage = true }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: ride.symbol).font(.daily(size: 22, weight: .semibold)).frame(width: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ride.title).font(.daily(size: 17, weight: .bold)).lineLimit(1)
                    Text(tomorrow ? "Tomorrow at " + time(ride.start) : time(ride.start) + ", there by " + time(ride.end))
                        .font(.daily(size: 14)).opacity(0.9).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(spacing: 0) {
                    Text(soon ? "Leave in" : "Leave by").font(.daily(size: 13)).opacity(0.9)
                    Text(soon ? "\(minutes) min" : time(leaveBy))
                        .font(.daily(size: 20, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: 88)
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(minHeight: 68)
            .background(Palette.spotRide, in: TicketShape())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .accessibilityHint("Opens your commute")
    }

    private var waterRow: some View {
        let ounces = water.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.reduce(0) { $0 + $1.ounces }
        return HStack(spacing: 10) {
            Image(systemName: "drop.fill").font(.daily(size: 15, weight: .semibold))
            Text("Water").font(.daily(size: 15))
            Spacer()
            Text("\(ounces) of \(MySchedule.waterGoalOz) oz").font(.daily(size: 15, weight: .bold))
            Button("+8") { context.insert(WaterEntry(ounces: 8)) }
                .buttonStyle(SpotPillStyle(fill: Palette.heroOn.opacity(0.16), ink: Palette.heroOn))
                .accessibilityLabel("Add 8 ounces of water")
        }
        .frame(minHeight: 48)
        .padding(.top, 8)
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

private extension OneThing.Spot {
    /// The meal or workout that's holding for a meeting or ride to end.
    var waiting: OneThing.Item? {
        if case .waiting(let item)? = line { return item }
        return nil
    }
}
#endif
