import Foundation
import SwiftData

/// Planning a week: which dinners fill the gaps, what to cook on Sunday, and what the dishes need.
enum OnePlan {
    /// A planned meal that still has to be cooked. Eating out and leftovers aren't.
    struct Dish: Equatable, Hashable {
        var day: Date
        var slot: MealSlot
        var title: String
    }

    // MARK: Weeks

    /// Monday to Sunday, `ahead` weeks from now.
    static func week(_ ahead: Int, data: OneData) -> [Date] {
        let day = Calendar.current.date(byAdding: .day, value: 7 * ahead, to: data.now) ?? data.now
        return data.week(of: day)
    }

    static func weekTitle(_ ahead: Int) -> String {
        switch ahead {
        case 0: return "This week"
        case 1: return "Next week"
        default: return "In \(ahead) weeks"
        }
    }

    /// "Jan 18 to 24", "Jan 29 to Feb 4".
    static func range(from first: Date, to last: Date) -> String {
        let cal = Calendar.current
        let start = first.formatted(.dateTime.month(.abbreviated).day())
        if cal.isDate(first, inSameDayAs: last) { return start }
        let sameMonth = cal.isDate(first, equalTo: last, toGranularity: .month)
        let end = sameMonth ? "\(cal.component(.day, from: last))" : last.formatted(.dateTime.month(.abbreviated).day())
        return start + " to " + end
    }

    /// What's planned on these days and not eaten yet, from today on.
    static func dishes(in days: [Date], data: OneData) -> [Dish] {
        let today = Calendar.current.startOfDay(for: data.now)
        let slots: [MealSlot] = [.breakfast, .lunch, .snack, .dinner]
        var out: [Dish] = []
        for day in days where day >= today {
            for slot in slots {
                guard let plan = data.plan(slot, on: day), !plan.isEatingOut, !plan.title.hasPrefix(Leftovers.prefix),
                      data.logged(slot, on: day).isEmpty, !data.isChecked(slot.rawValue, on: day) else { continue }
                out.append(Dish(day: day, slot: slot, title: plan.title))
            }
        }
        return out
    }

    /// Days you can still plan a dinner for.
    static func emptyDinners(in days: [Date], data: OneData) -> [Date] {
        let today = Calendar.current.startOfDay(for: data.now)
        return days.filter { day in
            day >= today && data.plan(.dinner, on: day) == nil && data.logged(.dinner, on: day).isEmpty
                && !data.isChecked(MealSlot.dinner.rawValue, on: day)
        }
    }

    // MARK: Filling empty dinners

    struct EmptyDinner: Equatable {
        var day: Date
        var trains: Bool
    }

    struct Candidate: Equatable {
        var title: String
        /// In one meal of it.
        var protein = 0
        /// How many ingredients you'd have to buy.
        var missing = 0
        /// Something at home it uses that goes off this week, and its last day.
        var saves: String? = nil
        var useBy: Date? = nil
        /// Lunch recipes only help out when there aren't enough dinners.
        var isDinner = true
    }

    struct Pick: Equatable {
        var day: Date
        var title: String
    }

    /// Picks a dinner for each empty day. Food that goes off this week is used first, days with a workout
    /// get the most protein, and the rest goes by how little you have to buy. Nothing repeats until every
    /// recipe is used. `taken` are the dinners already in the week.
    static func fill(_ empty: [EmptyDinner], from candidates: [Candidate], taken: Set<String>) -> [Pick] {
        let days = empty.sorted { $0.day < $1.day }
        let ranked = candidates.sorted(by: comesFirst)
        guard !days.isEmpty, !ranked.isEmpty else { return [] }
        var pool = ranked.filter { !taken.contains($0.title) }
        var picks: [Date: String] = [:]

        var saved = Set<String>()
        let rescues = pool.filter { $0.useBy != nil && $0.saves != nil }.sorted { a, b in
            let first = a.useBy ?? .distantFuture, second = b.useBy ?? .distantFuture
            return first == second ? comesFirst(a, b) : first < second
        }
        for dish in rescues {
            guard let food = dish.saves, let useBy = dish.useBy, !saved.contains(food),
                  let next = days.first(where: { picks[$0.day] == nil }), next.day <= useBy else { continue }
            picks[next.day] = dish.title
            saved.insert(food)
            pool.removeAll { $0.title == dish.title }
        }

        let rest = days.filter { picks[$0.day] == nil }
        var turn = 0
        while pool.count < rest.count {
            pool.append(ranked[turn % ranked.count])
            turn += 1
        }
        for next in rest where next.trains {
            var best = 0
            for index in pool.indices where pool[index].protein > pool[best].protein { best = index }
            picks[next.day] = pool.remove(at: best).title
        }
        for next in rest where !next.trains { picks[next.day] = pool.removeFirst().title }

        return days.compactMap { next -> Pick? in
            guard let title = picks[next.day] else { return nil }
            return Pick(day: next.day, title: title)
        }
    }

    private static func comesFirst(_ a: Candidate, _ b: Candidate) -> Bool {
        if a.isDinner != b.isDinner { return a.isDinner }
        if a.missing != b.missing { return a.missing < b.missing }
        return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
    }

    /// Your recipes as dinners to pick from. Ones you didn't like are left out, and lunches only come in
    /// when there are fewer dinners than `count`.
    static func candidates(from recipes: [Recipe], stock: [FridgeItem], through last: Date, count: Int,
                           now: Date = .now) -> [Candidate] {
        let liked = recipes.filter { $0.feelingRaw != "disliked" }
        let dinners = liked.filter { $0.slot == .dinner }
        let lunches = dinners.count < count ? liked.filter { $0.slot == .lunch } : []
        return (dinners + lunches).map { recipe in
            let soon = saves(recipe.ingredients, stock: stock, through: last, now: now)
            return Candidate(title: recipe.name, protein: recipe.nutrition(for: recipe.unitsPerMeal).protein ?? 0,
                             missing: missing(recipe.ingredients, stock: stock, now: now),
                             saves: soon?.name, useBy: soon?.useBy, isDinner: recipe.slot == .dinner)
        }
    }

    private static func cores(_ lines: [String]) -> [String] {
        lines.map { MealSwap.core($0) }.filter { !$0.isEmpty && !PantryMatch.isBasic($0) }
    }

    private static func missing(_ lines: [String], stock: [FridgeItem], now: Date) -> Int {
        let names = stock.filter { !$0.isLeftover && Fridge.status(of: $0, now: now) != .expired }.map(\.name)
        return cores(lines).filter { !Fridge.have($0, in: names) }.count
    }

    /// The first thing at home that these ingredients use and that goes off by `last`.
    static func saves(_ lines: [String], stock: [FridgeItem], through last: Date,
                      now: Date = .now) -> (name: String, useBy: Date)? {
        let cal = Calendar.current
        let end = cal.startOfDay(for: last)
        var found: [(name: String, useBy: Date)] = []
        for core in cores(lines) {
            for item in PantryMatch.matches(core, in: stock, now: now) {
                guard let useBy = item.useBy.map({ cal.startOfDay(for: $0) }), useBy <= end,
                      Fridge.status(of: item, now: now) != .expired else { continue }
                found.append((name: item.name, useBy: useBy))
            }
        }
        return found.min { $0.useBy < $1.useBy }
    }

    /// The green line under a dinner: "Uses up the spinach", "48 g of protein after chest".
    static func reason(protein: Int?, workout: String?, saves: String?) -> String? {
        if let saves { return "Uses up the " + PantryMatch.mid(saves) }
        guard let protein, protein > 0 else { return nil }
        let amount = "\(protein) g of protein"
        return workout.map { amount + " after " + PantryMatch.mid($0) } ?? amount
    }

    // MARK: Cooking ahead

    /// One dish to cook, for every meal of the week it's planned for.
    struct Cook: Equatable, Identifiable {
        var title: String
        /// The planned meals, in order.
        var dishes: [Dish]
        /// Meals in one batch.
        var makes: Int
        /// Ingredient lines for one batch.
        var lines: [String]
        var id: String { title }

        /// How often to make it to cover every planned meal.
        var batches: Int { max(1, (dishes.count + max(makes, 1) - 1) / max(makes, 1)) }
        var meals: Int { batches * max(makes, 1) }
    }

    /// The dishes to cook, the first one you need at the top. Ones without a saved recipe are left out.
    static func cooks(for dishes: [Dish], recipes: [Recipe]) -> [Cook] {
        var out: [Cook] = []
        for dish in dishes.sorted(by: { $0.day < $1.day }) {
            if let index = out.firstIndex(where: { $0.title == dish.title }) {
                out[index].dishes.append(dish)
            } else if let recipe = recipes.first(where: { $0.name == dish.title }) {
                out.append(Cook(title: dish.title, dishes: [dish], makes: recipe.mealCount, lines: recipe.ingredients))
            }
        }
        return out
    }

    struct Prep: Equatable {
        /// The Sunday before the week. Nil once it's over.
        var day: Date?
        var ahead: [Cook]
        /// Cooked food keeps four days, so these wait for their own day.
        var later: [Cook]
    }

    static func prep(_ cooks: [Cook], monday: Date, now: Date = .now) -> Prep {
        let cal = Calendar.current
        guard let sunday = cal.date(byAdding: .day, value: -1, to: monday), sunday >= cal.startOfDay(for: now),
              let last = cal.date(byAdding: .day, value: 4, to: sunday) else {
            return Prep(day: nil, ahead: cooks, later: [])
        }
        let ahead = cooks.filter { cook in cook.dishes.contains { $0.day <= last } }
        return Prep(day: sunday, ahead: ahead, later: cooks.filter { !ahead.contains($0) })
    }

    /// "Mon and Wed", or "Mon dinner and Tue lunch" when it isn't only dinners.
    static func when(_ dishes: [Dish]) -> String {
        let onlyDinners = dishes.allSatisfy { $0.slot == .dinner }
        return PantryMatch.list(dishes.map { dish in
            let day = dish.day.formatted(.dateTime.weekday(.abbreviated))
            return onlyDinners ? day : day + " " + dish.slot.rawValue
        })
    }

    /// "2 dishes cover 3 dinners and 1 lunch."
    static func cover(_ cooks: [Cook]) -> String {
        let all = cooks.flatMap(\.dishes)
        let slots: [MealSlot] = [.dinner, .lunch, .breakfast, .snack]
        let parts = slots.compactMap { slot -> String? in
            let count = all.filter { $0.slot == slot }.count
            return count == 0 ? nil : counted(count, slot.rawValue, slot == .lunch ? "lunches" : slot.rawValue + "s")
        }
        return counted(cooks.count, "dish covers ", "dishes cover ") + PantryMatch.list(parts) + "."
    }

    /// "1 dinner", "3 dinners".
    static func counted(_ count: Int, _ one: String, _ many: String) -> String {
        "\(count) " + (count == 1 ? one : many)
    }

    // MARK: Groceries

    /// Everything the dishes need, a line for each batch you'll make.
    static func needs(for dishes: [Dish], recipes: [Recipe]) -> [PantryMatch.Need] {
        PantryMatch.needs(of: cooks(for: dishes, recipes: recipes).map { cook in
            (lines: Array(repeating: cook.lines, count: cook.batches).flatMap { $0 }, dishes: cook.dishes)
        })
    }

    /// "For the week of Jan 18, from the dinners you planned".
    static func listTitle(_ dishes: [Dish], data: OneData) -> String? {
        guard let first = dishes.map(\.day).min(), let last = dishes.map(\.day).max() else { return nil }
        let meals = dishes.allSatisfy { $0.slot == .dinner } ? "dinners" : "meals"
        let week = data.week(of: first)
        if let monday = week.first, let sunday = week.last, last <= sunday {
            return "For the week of " + monday.formatted(.dateTime.month(.abbreviated).day()) + ", from the \(meals) you planned"
        }
        return "From the \(meals) you planned, " + range(from: first, to: last)
    }

    // MARK: Changing a dinner

    /// Plans a dinner, or clears the day when `title` is nil. Returns the way back.
    static func setDinner(_ title: String?, on day: Date, plans: [MealPlan], context: ModelContext) -> () -> Void {
        let key = DayKey.of(day)
        guard let current = plans.first(where: { $0.dayKey == key && $0.slot == .dinner }) else {
            guard let title else { return {} }
            let added = MealPlan(dayKey: key, slot: .dinner, title: title)
            context.insert(added)
            return { if PantryMatch.isAlive(added) { context.delete(added) } }
        }
        let before = current.title
        if let title {
            current.title = title
            return { if PantryMatch.isAlive(current) { current.title = before } }
        }
        context.delete(current)
        return { context.insert(MealPlan(dayKey: key, slot: .dinner, title: before)) }
    }
}
