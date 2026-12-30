import SwiftUI
import SwiftData

/// Everything the new pages know about a day, from one set of queries (see `OneScope`).
/// Read-only: changes go through `MealLog`, `WorkoutStarter`, `Routines` and the model context.
struct OneData {
    var now: Date
    var planner: DayPlanner
    var plans: [MealPlan]
    var checks: [BlockCheck]
    var events: [CustomEvent]
    var food: [FoodEntry]
    var recipes: [Recipe]
    var stock: [FridgeItem]
    var groceries: [GroceryItem]
    var templates: [WorkoutTemplate]
    /// Newest first.
    var sessions: [WorkoutSession]
    var sets: [SetLog]

    private var cal: Calendar { .current }

    // MARK: The day in order

    /// Meals, workouts, rides, work and events for a day. Breakfast and the snack after training are added
    /// here; the older pages don't show them.
    func items(on day: Date) -> [OneThing.Item] {
        let blocks = self.blocks(on: day)
        var items = blocks.map { item(for: $0, on: day) }
        items.append(meal(.breakfast, at: MySchedule.breakfast.on(day), on: day))
        if let snack = snackTime(on: day, items: items), snackName(on: day) != nil {
            items.append(meal(.snack, at: snack, on: day))
        }
        return items.sorted { $0.start < $1.start }
    }

    /// The timeline blocks behind `items`, for the sheets that change one (`StepDayEdit`).
    func blocks(on day: Date) -> [TimelineBlock] {
        planner.blocks(for: day, lunchNote: nil, dinnerNote: nil, events: events, calendar: true)
    }

    private func item(for block: TimelineBlock, on day: Date) -> OneThing.Item {
        if let slot = OneThing.mealSlot(of: block.id) { return meal(slot, at: block.start, on: day) }
        let checked = isChecked(block.id, on: day)
        if OneThing.kind(of: block) == .workout {
            return OneThing.item(from: block, title: workoutName(on: day) ?? block.title,
                                 done: checked || session(on: day)?.finishedAt != nil)
        }
        return OneThing.item(from: block, done: checked)
    }

    private func meal(_ slot: MealSlot, at start: Date, on day: Date) -> OneThing.Item {
        OneThing.Item(id: slot.rawValue, title: mealTitle(slot, on: day), start: start,
                      end: start.addingTimeInterval(NowPlan.defaultLength), kind: .meal, symbol: "fork.knife",
                      done: isChecked(slot.rawValue, on: day) || !logged(slot, on: day).isEmpty)
    }

    /// A quarter of an hour after training, else the middle of the afternoon if you planned one.
    private func snackTime(on day: Date, items: [OneThing.Item]) -> Date? {
        if let workout = items.first(where: { $0.kind == .workout }) { return workout.end.addingTimeInterval(15 * 60) }
        guard plan(.snack, on: day) != nil else { return nil }
        let lunch = MySchedule.lunch.on(day), dinner = MySchedule.dinner.on(day)
        return lunch.addingTimeInterval(max(dinner.timeIntervalSince(lunch), 0) / 2)
    }

    /// What to eat after training: what you planned, else your snack with the most protein.
    private func snackName(on day: Date) -> String? {
        if let plan = plan(.snack, on: day) { return plan.title }
        if let had = logged(.snack, on: day).first { return had.name }
        return recipes.filter { $0.slot == .snack }
            .max { ($0.proteinPerServing ?? 0) < ($1.proteinPerServing ?? 0) }?.name
    }

    func isChecked(_ id: String, on day: Date) -> Bool {
        let key = DayKey.of(day)
        return checks.contains { $0.dayKey == key && $0.blockID == id }
    }

    // MARK: Food

    func plan(_ slot: MealSlot, on day: Date) -> MealPlan? {
        let key = DayKey.of(day)
        return plans.first { $0.dayKey == key && $0.slot == slot }
    }

    /// The dish: what you had, what you planned, or "Breakfast" if there's nothing yet.
    func mealTitle(_ slot: MealSlot, on day: Date) -> String {
        if let plan = plan(slot, on: day) { return plan.isEatingOut ? "Eating out" : plan.title }
        if let had = logged(slot, on: day).first { return had.name }
        if slot == .snack, let name = snackName(on: day) { return name }
        return slot.title
    }

    /// True when there's a dish to log for this meal, not just its name.
    func isPlanned(_ slot: MealSlot, on day: Date) -> Bool {
        plan(slot, on: day) != nil || (slot == .snack && snackName(on: day) != nil)
    }

    /// The saved recipe behind a dish's name, leftovers included.
    func recipe(for title: String) -> Recipe? {
        let dish = Leftovers.dish(from: title)
        return recipes.first { $0.name == dish }
    }

    /// Protein in one meal of a dish.
    func protein(of title: String) -> Int? {
        recipe(for: title).flatMap { $0.nutrition(for: $0.unitsPerMeal).protein }
    }

    func calories(of title: String) -> Int? {
        recipe(for: title).flatMap { $0.nutrition(for: $0.unitsPerMeal).calories }
    }

    func eaten(on day: Date) -> [FoodEntry] {
        food.filter { cal.isDate($0.date, inSameDayAs: day) }
    }

    func logged(_ slot: MealSlot, on day: Date) -> [FoodEntry] { eaten(on: day).filter { $0.slot == slot } }

    func proteinEaten(on day: Date) -> Int { eaten(on: day).compactMap(\.protein).reduce(0, +) }
    func caloriesEaten(on day: Date) -> Int { eaten(on: day).compactMap(\.calories).reduce(0, +) }

    /// Servings of this dish already waiting in the kitchen.
    func leftover(of title: String) -> FridgeItem? {
        let name = Leftovers.name(for: Leftovers.dish(from: title))
        return stock.first {
            $0.isLeftover && Fridge.status(of: $0, now: now) != .expired && ($0.name == title || $0.name == name)
        }
    }

    // MARK: Training

    /// Whether a day has a workout planned that you haven't called off.
    func trains(on day: Date) -> Bool {
        guard let type = planner.type(for: day) else { return false }
        let off = Routines.overrides(for: DayKey.of(day))
        return Routines.steps(for: type).contains { $0.kind == .gym && off[$0.id]?.skipped != true }
    }

    /// The day's lifting. A run you logged by itself doesn't count as the workout you planned.
    func session(on day: Date) -> WorkoutSession? {
        sessions.first { cal.isDate($0.date, inSameDayAs: day) && !$0.exercises.isEmpty }
    }

    /// Any workout still going, even one left open yesterday.
    var openSession: WorkoutSession? { sessions.first { $0.finishedAt == nil } }

    /// The name of a day's workout. Days ahead take turns from the last one you finished.
    func workoutName(on day: Date) -> String? {
        if let done = session(on: day) { return done.templateName }
        let today = cal.startOfDay(for: now), target = cal.startOfDay(for: day)
        guard target >= today else { return nil }
        let names = templates.filter { !$0.isCardio }.sorted { $0.order < $1.order }.map(\.name)
        guard let next = WorkoutTemplate.nextName(templates: templates, sessions: sessions),
              let first = names.firstIndex(of: next) else { return nil }
        var ahead = 0
        var walk = today
        // A workout still open today is the one before `next`'s turn comes.
        while walk < target {
            if trains(on: walk), session(on: walk)?.finishedAt == nil { ahead += 1 }
            guard let tomorrow = cal.date(byAdding: .day, value: 1, to: walk) else { break }
            walk = tomorrow
        }
        return names[(first + ahead) % names.count]
    }

    func template(named name: String?) -> WorkoutTemplate? { templates.first { $0.name == name } }

    /// "160 × 8", with the coach's reason, for a lift's next time.
    func target(for exercise: String) -> Coach.Target? {
        Coach.target(lastSets: GymHistory.lastSets(for: exercise, excluding: nil, in: sets))
    }

    // MARK: Weeks

    /// Monday to Sunday around a day.
    func week(of day: Date) -> [Date] {
        let start = cal.startOfDay(for: day)
        let weekday = cal.component(.weekday, from: start)   // 1 = Sunday
        guard let monday = cal.date(byAdding: .day, value: -((weekday + 5) % 7), to: start) else { return [start] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
    }
}

/// Runs the queries once and hands a page its `OneData`, again every minute.
struct OneScope<Content: View>: View {
    @Query private var overrides: [DayTypeOverride]
    @Query private var plans: [MealPlan]
    @Query private var checks: [BlockCheck]
    @Query private var events: [CustomEvent]
    @Query(sort: \FoodEntry.date) private var food: [FoodEntry]
    @Query(sort: \Recipe.createdAt) private var recipes: [Recipe]
    @Query(sort: \FridgeItem.addedAt) private var stock: [FridgeItem]
    @Query(sort: \GroceryItem.createdAt) private var groceries: [GroceryItem]
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query private var sets: [SetLog]
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage(Pref.revision) private var revision = 0

    @ViewBuilder let content: (OneData) -> Content

    var body: some View {
        // Settings live outside the database, and calendars outside the app: both redraw through these.
        let _ = revision
        let _ = CalendarSync.shared.revision
        TimelineView(.everyMinute) { tick in
            content(OneData(now: tick.date, planner: DayPlanner(pattern: pattern, overrides: overrides),
                            plans: plans, checks: checks, events: events, food: food, recipes: recipes, stock: stock,
                            groceries: groceries, templates: templates, sessions: sessions, sets: sets))
        }
    }
}
