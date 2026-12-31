import Foundation
import SwiftData

/// Logging, skipping and starting from the new pages, each with a way back.
enum MealLog {
    enum Outcome {
        /// Logged. `undo` takes it all back.
        case logged(String, undo: () -> Void)
        /// Logged, and there's more than one serving: ask how much was made and eaten (`LeftoversSheet`).
        case leftovers(LeftoversDraft)
        /// You planned to eat out: open the log with this.
        case eatingOut(LogDraft)
        /// Nothing planned for this meal: open the swap list.
        case nothingPlanned
    }

    /// Logs the dish planned for a meal. Leftovers in the kitchen go down by one serving.
    static func eat(_ slot: MealSlot, on day: Date, data: OneData, context: ModelContext) -> Outcome {
        if data.plan(slot, on: day)?.isEatingOut == true { return .eatingOut(LogDraft(slot: slot, source: .out)) }
        guard data.isPlanned(slot, on: day) else { return .nothingPlanned }
        let title = data.mealTitle(slot, on: day)
        let recipe = data.recipe(for: title)
        let n = recipe?.nutrition(for: recipe?.unitsPerMeal ?? 1)
        let entry = FoodEntry(slot: slot, name: title, source: .prepped,
                              calories: n?.calories, protein: n?.protein, carbs: n?.carbs, fat: n?.fat)
        context.insert(entry)
        let mark = check(slot.rawValue, on: day, data: data, context: context)

        if let kept = data.leftover(of: title) {
            let before = kept.quantity
            let left = Leftovers.servings(in: before) - 1
            // The last serving leaves the kitchen; Undo puts an identical one back.
            let copy = kept.copy()
            if left > 0 { kept.quantity = Leftovers.quantity(left) } else { context.delete(kept) }
            return .logged(title + " logged") {
                remove(entry, mark, context: context)
                if left <= 0 {
                    context.insert(copy)
                } else if PantryMatch.isAlive(kept) {
                    kept.quantity = before
                }
            }
        }
        if let recipe, recipe.mealCount > 1, slot != .snack, !title.hasPrefix(Leftovers.prefix) {
            return .leftovers(LeftoversDraft(entry: entry, recipe: recipe))
        }
        return .logged(title + " logged") {
            remove(entry, mark, context: context)
        }
    }

    /// The meal may have been deleted by hand before Undo was tapped.
    private static func remove(_ entry: FoodEntry, _ mark: BlockCheck?, context: ModelContext) {
        if PantryMatch.isAlive(entry) { context.delete(entry) }
        if let mark, PantryMatch.isAlive(mark) { context.delete(mark) }
    }

    /// Checks something off without logging it. Returns the way back, or nil if it was checked already.
    static func skip(_ id: String, on day: Date, data: OneData, context: ModelContext) -> (() -> Void)? {
        guard let mark = check(id, on: day, data: data, context: context) else { return nil }
        return {
            if PantryMatch.isAlive(mark) { context.delete(mark) }
        }
    }

    private static func check(_ id: String, on day: Date, data: OneData, context: ModelContext) -> BlockCheck? {
        guard !data.isChecked(id, on: day) else { return nil }
        let mark = BlockCheck(dayKey: DayKey.of(day), blockID: id)
        context.insert(mark)
        return mark
    }

    /// Takes a workout off one day. Returns the way back.
    static func rest(step id: String, on day: Date) -> () -> Void {
        let key = DayKey.of(day)
        let before = Routines.overrides(for: key)[id]
        Routines.setOverride(StepOverride(skipped: true), step: id, dayKey: key)
        Pref.bump()
        return {
            Routines.setOverride(before, step: id, dayKey: key)
            Pref.bump()
        }
    }
}
