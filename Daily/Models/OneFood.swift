import Foundation
import SwiftData

/// Rules for the Food pages in the One thing look: which meal leads, what a row says, what you have a lot.
enum OneFood {
    // MARK: The day's meals

    /// One line on the Food page: a meal still to eat, or something you had.
    struct Meal: Identifiable {
        var id: String
        var slot: MealSlot
        var title: String
        var start: Date
        var done: Bool
        /// There's a dish to log, not just "Lunch".
        var planned: Bool
        var protein: Int?
        var calories: Int?
        /// What was logged, so it can be opened and changed.
        var entry: FoodEntry?
    }

    /// Today's meals in order. What you logged stands in for the plan, and food logged outside the
    /// day's meals (a snack, a second lunch) gets a line of its own.
    static func meals(items: [OneThing.Item], entries: [FoodEntry], planned: (MealSlot) -> Bool,
                      nutrition: (String) -> (protein: Int?, calories: Int?)) -> [Meal] {
        var used = Set<MealSlot>()
        var list: [Meal] = []
        for item in items where item.kind == .meal {
            guard let slot = OneThing.mealSlot(of: item.id), used.insert(slot).inserted else { continue }
            let had = logged(slot, in: entries, first: item.start)
            if had.isEmpty {
                let protein: Int? = item.done ? nil : nutrition(item.title).protein
                let calories: Int? = item.done ? nil : nutrition(item.title).calories
                list.append(Meal(id: slot.rawValue, slot: slot, title: item.title, start: item.start, done: item.done,
                                 planned: planned(slot), protein: protein, calories: calories, entry: nil))
            } else {
                list += had
            }
        }
        for slot in MealSlot.allCases where !used.contains(slot) {
            list += logged(slot, in: entries, first: nil)
        }
        return list.sorted { $0.start < $1.start }
    }

    /// What was logged for one meal. The first one sits at the meal's own time.
    private static func logged(_ slot: MealSlot, in entries: [FoodEntry], first: Date?) -> [Meal] {
        let had = entries.filter { $0.slot == slot }.sorted { $0.date < $1.date }
        return had.enumerated().map { index, entry -> Meal in
            Meal(id: index == 0 ? slot.rawValue : slot.rawValue + "-\(index)", slot: slot, title: entry.name,
                 start: index == 0 ? (first ?? entry.date) : entry.date, done: true, planned: true,
                 protein: entry.protein, calories: entry.calories, entry: entry)
        }
    }

    static func meals(on day: Date, data: OneData) -> [Meal] {
        meals(items: data.items(on: day), entries: data.eaten(on: day),
              planned: { data.isPlanned($0, on: day) },
              nutrition: { (protein: data.protein(of: $0), calories: data.calories(of: $0)) })
    }

    /// The meal that leads the page: one that's due, else the first one still to come.
    /// With `workouts` the day's training counts too (the dots at the top).
    static func next(_ items: [OneThing.Item], at now: Date, workouts: Bool = false) -> OneThing.Item? {
        let open = items.filter { item in
            let counts = item.kind == .meal || (workouts && item.kind == .workout)
            return counts && !item.done && OneThing.lapses(item) > now
        }
        let due = open.filter { $0.start.addingTimeInterval(-OneThing.early) <= now }
        if let latest = due.max(by: { $0.start < $1.start }) { return latest }
        return open.min { $0.start < $1.start }
    }

    // MARK: Protein bar

    enum Part: Equatable { case eaten, planned, open }

    struct Segment: Identifiable, Equatable {
        var id: Int
        /// 0...1 of the bar.
        var share: Double
        var part: Part
    }

    /// One piece per meal, as wide as its protein. What nobody planned yet stays open.
    static func segments(eaten: [Int], planned: [Int], goal: Int) -> [Segment] {
        var parts: [(grams: Int, part: Part)] = []
        for grams in eaten where grams > 0 { parts.append((grams: grams, part: .eaten)) }
        for grams in planned where grams > 0 { parts.append((grams: grams, part: .planned)) }
        let sum = parts.reduce(0) { $0 + $1.grams }
        let total = max(goal, sum, 1)
        if total > sum { parts.append((grams: total - sum, part: .open)) }
        return parts.enumerated().map { index, piece -> Segment in
            Segment(id: index, share: Double(piece.grams) / Double(total), part: piece.part)
        }
    }

    // MARK: Words

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// "46 g protein, 690 cal"
    static func nutritionLine(protein: Int?, calories: Int?) -> String {
        var parts: [String] = []
        if let protein { parts.append("\(protein) g protein") }
        if let calories { parts.append(calories.formatted() + " cal") }
        return parts.joined(separator: ", ")
    }

    /// The quiet line under a meal: "Lunch, 42 g protein, 620 cal".
    static func line(for meal: Meal) -> String {
        if meal.done, meal.entry == nil { return meal.slot.title + ", nothing logged" }
        if !meal.planned { return time(meal.start) + ", nothing planned yet" }
        let numbers = nutritionLine(protein: meal.protein, calories: meal.calories)
        return numbers.isEmpty ? meal.slot.title : meal.slot.title + ", " + numbers
    }

    /// "Snack, after chest" on a day with training, else "Snack at 3:00 PM".
    static func when(_ slot: MealSlot, start: Date, workout: String?, at workoutStart: Date?) -> String {
        guard let workout, let workoutStart else { return slot.title + " at " + time(start) }
        return slot.title + (start < workoutStart ? ", before " : ", after ") + workout.lowercased()
    }

    static func daySum(protein: Int, calories: Int) -> String {
        if protein > 0, calories > 0 { return "\(protein) g of protein and \(calories.formatted()) calories." }
        if protein > 0 { return "\(protein) g of protein." }
        if calories > 0 { return calories.formatted() + " calories." }
        return "Nothing more to eat today."
    }

    static func dinnersLine(_ count: Int) -> String {
        switch count {
        case 0: return "All picked"
        case 1: return "1 dinner to pick"
        default: return "\(count) dinners to pick"
        }
    }

    // MARK: Recipes

    struct Pick: Identifiable {
        var recipe: Recipe
        var haveAll: Bool
        var id: PersistentIdentifier { recipe.persistentModelID }
    }

    /// Every recipe, what you can make right now first (`MealSwap` does the comparing).
    static func picks(_ recipes: [Recipe], stock: [FridgeItem], now: Date) -> [Pick] {
        let kitchen = stock.filter { !$0.isLeftover }.map { item -> MealSwap.Stock in
            MealSwap.Stock(name: item.name, status: Fridge.status(of: item, now: now))
        }
        let sources = recipes.map { MealSwap.Source(name: $0.name, ingredients: $0.ingredients) }
        var place: [String: Int] = [:]
        var ready = Set<String>()
        for (index, option) in MealSwap.options(recipes: sources, stock: kitchen).enumerated() {
            place[option.title] = index
            if option.haveAll { ready.insert(option.title) }
        }
        let ordered = recipes.enumerated().sorted { a, b in
            let first: Int = place[a.element.name] ?? Int.max
            let second: Int = place[b.element.name] ?? Int.max
            return first == second ? a.offset < b.offset : first < second
        }
        return ordered.map { Pick(recipe: $0.element, haveAll: ready.contains($0.element.name)) }
    }

    enum Filter: Hashable, Identifiable {
        case canMake, highProtein, best, slot(MealSlot)

        var id: String { title }

        var title: String {
            switch self {
            case .canMake: return "You can make now"
            case .highProtein: return "High protein"
            case .best: return "Your best"
            case .slot(let slot): return slot.title
            }
        }

        func includes(_ pick: Pick) -> Bool {
            switch self {
            case .canMake: return pick.haveAll
            case .highProtein: return (OneFood.mealProtein(pick.recipe) ?? 0) >= OneFood.highProtein
            case .best: return pick.recipe.ratedFeeling == .loved
            case .slot(let slot): return pick.recipe.slot == slot
            }
        }
    }

    /// Grams in one meal.
    static let highProtein = 30

    static func mealProtein(_ recipe: Recipe) -> Int? { recipe.nutrition(for: recipe.unitsPerMeal).protein }

    /// Only the chips that would find something, apart from the first.
    static func filters(for picks: [Pick]) -> [Filter] {
        var list: [Filter] = [.canMake]
        for filter in [Filter.highProtein, .best] where picks.contains(where: { filter.includes($0) }) {
            list.append(filter)
        }
        let slots = MealSlot.allCases.filter { slot in picks.contains { $0.recipe.slot == slot } }
        if slots.count > 1 { list += slots.map { Filter.slot($0) } }
        return list
    }

    static func search(_ query: String, filter: Filter?, in picks: [Pick]) -> [Pick] {
        picks.filter { pick in
            if let filter, !filter.includes(pick) { return false }
            return RecipeSearch.matches(query, fields: RecipeSearch.fields(of: pick.recipe))
        }
    }

    /// Under a recipe's name: "46 g protein, 690 cal", or its meal when there are no numbers.
    static func line(for recipe: Recipe) -> String {
        let n = recipe.nutrition(for: recipe.unitsPerMeal)
        let numbers = nutritionLine(protein: n.protein, calories: n.calories)
        return numbers.isEmpty ? recipe.slot.title : numbers
    }

    /// "Makes 4 servings. 46 g protein and 690 cal each. Reheats well."
    static func about(_ recipe: Recipe) -> String {
        var text = "Makes " + recipe.amountLabel(Double(recipe.servings)) + "."
        let n = recipe.nutrition(for: recipe.unitsPerMeal)
        var parts: [String] = []
        if let protein = n.protein { parts.append("\(protein) g protein") }
        if let calories = n.calories { parts.append(calories.formatted() + " cal") }
        if !parts.isEmpty {
            let single = recipe.unitsPerMeal == 1 && !recipe.hasCustomUnit
            text += " " + parts.joined(separator: " and ") + (single ? " each." : " a meal.")
        }
        let note = recipe.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = note.last { text += " " + note + (last.isPunctuation ? "" : ".") }
        return text
    }

    // MARK: Steps

    struct Step: Equatable {
        /// A few words when the step starts with a short sentence, else the whole step.
        var title: String
        var detail: String
    }

    /// Endings that look like the end of a sentence but aren't: "2 tbsp. oil".
    private static let shortForms: Set<String> = [
        "tbsp", "tsp", "oz", "lb", "lbs", "approx", "min", "mins", "hr", "hrs", "sec", "secs", "pkg", "qt", "pt", "no", "vs", "etc"
    ]

    /// "Sear the salmon. Skin side down in a hot pan." → "Sear the salmon" and the rest.
    static func step(_ line: String) -> Step {
        // Imported steps sometimes carry their own numbers.
        let text = line
            .replacingOccurrences(of: "^\\s*(step\\s*)?\\d+[.):]\\s+", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let ends = [". ", ": "].compactMap { text.range(of: $0) }
        if let end = ends.min(by: { $0.lowerBound < $1.lowerBound }) {
            let head = String(text[..<end.lowerBound])
            let tail = text[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            let lastWord = head.split(separator: " ").last.map { $0.lowercased() } ?? ""
            if !tail.isEmpty, head.count >= 3, head.count <= 48, !shortForms.contains(lastWord) {
                return Step(title: head, detail: tail.prefix(1).uppercased() + tail.dropFirst())
            }
        }
        return Step(title: text.hasSuffix(".") ? String(text.dropLast()) : text, detail: "")
    }

    /// How big a step's words can be on the cooking page.
    static func wordSize(_ text: String) -> Double {
        switch text.count {
        case ...28: return 46
        case ...60: return 34
        case ...140: return 26
        default: return 22
        }
    }

    /// Words in an ingredient that say nothing about what it is.
    private static let filler: Set<String> = ["and", "the", "for", "with", "fresh", "extra", "taste", "your", "any"]

    /// The ingredients a step names, with their amounts.
    static func mentioned(in step: String, ingredients: [String]) -> [String] {
        // Whole words, so "boil" doesn't bring up the oil.
        let said = Set(step.lowercased().split(whereSeparator: { !$0.isLetter }).map { Fridge.key(String($0)) })
        return ingredients.filter { line in
            let words = MealSwap.core(line).split(separator: " ").map(String.init)
            return words.contains { $0.count > 2 && !filler.contains($0) && said.contains(Fridge.key($0)) }
        }
    }

    /// 300 → "5:00", 3900 → "1:05:00".
    static func clock(_ seconds: Int) -> String {
        let s = max(seconds, 0)
        let hours = s / 3600
        let minutes = (s % 3600) / 60
        let rest = s % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, rest) }
        return String(format: "%d:%02d", minutes, rest)
    }

    // MARK: Logging something else

    /// Something you can log again as it was.
    struct Usual: Identifiable, Equatable {
        var name: String
        var count: Int = 1
        var last: Date
        var calories: Int?
        var protein: Int?
        var carbs: Int?
        var fat: Int?
        var source: MealSource = .cooked
        var restaurantID: UUID?
        var id: String { name }
    }

    private static func key(_ name: String) -> String {
        Leftovers.dish(from: name.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
    }

    /// What you had at least twice in the last 60 days, most often first, with its last numbers.
    static func usuals(_ food: [FoodEntry], now: Date, limit: Int = 5) -> [Usual] {
        let since = now.addingTimeInterval(-60 * 24 * 3600)
        let recent = food.filter { $0.date > since && $0.date <= now && !key($0.name).isEmpty }
        let groups = Dictionary(grouping: recent) { key($0.name) }
        let list = groups.values.compactMap { entries -> Usual? in
            guard entries.count > 1, var found = usual(from: entries) else { return nil }
            found.count = entries.count
            return found
        }
        let ordered = list.sorted { a, b in
            a.count != b.count ? a.count > b.count : a.last > b.last
        }
        return Array(ordered.prefix(limit))
    }

    /// The newest of these, with the numbers of the newest one that has any.
    private static func usual(from entries: [FoodEntry]) -> Usual? {
        let newest = entries.sorted { $0.date > $1.date }
        guard let last = newest.first else { return nil }
        let numbers = newest.first { $0.calories != nil } ?? last
        let name = Leftovers.dish(from: last.name.trimmingCharacters(in: .whitespacesAndNewlines))
        return Usual(name: name, last: last.date, calories: numbers.calories, protein: numbers.protein,
                     carbs: numbers.carbs, fat: numbers.fat, source: last.source, restaurantID: last.restaurantID)
    }

    static func usual(from recipe: Recipe) -> Usual {
        let n = recipe.nutrition(for: recipe.unitsPerMeal)
        return Usual(name: recipe.name, last: recipe.createdAt, calories: n.calories, protein: n.protein,
                     carbs: n.carbs, fat: n.fat)
    }

    /// What you typed, when it's a saved recipe or something you had before.
    static func match(_ text: String, recipes: [Recipe], food: [FoodEntry]) -> Usual? {
        let typed = key(text)
        guard !typed.isEmpty else { return nil }
        if let recipe = recipes.first(where: { key($0.name) == typed }) { return usual(from: recipe) }
        return usual(from: food.filter { key($0.name) == typed })
    }

    static func entry(from usual: Usual, slot: MealSlot, at date: Date) -> FoodEntry {
        let entry = FoodEntry(date: date, slot: slot, name: usual.name, source: usual.source,
                              calories: usual.calories, protein: usual.protein, carbs: usual.carbs, fat: usual.fat)
        entry.restaurantID = usual.restaurantID
        return entry
    }

    /// If a meal's last entry was deleted, the meal counts as open again.
    static func reopenIfCleared(_ slot: MealSlot, on day: Date, context: ModelContext) {
        let food = (try? context.fetch(FetchDescriptor<FoodEntry>())) ?? []
        guard !food.contains(where: { $0.slot == slot && Calendar.current.isDate($0.date, inSameDayAs: day) }) else { return }
        clearCheck(slot, on: day, context: context)
    }

    static func clearCheck(_ slot: MealSlot, on day: Date, context: ModelContext) {
        let key = DayKey.of(day)
        let checks = (try? context.fetch(FetchDescriptor<BlockCheck>())) ?? []
        for check in checks where check.dayKey == key && check.blockID == slot.rawValue { context.delete(check) }
    }

    // MARK: Adding a recipe

    /// What was pasted: the link in it, and the recipe's words when there's more than a link.
    static func pasted(_ text: String) -> (link: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let oneWord = trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        guard oneWord || trimmed.contains("://"), let url = InstagramFetcher.firstURL(in: trimmed) else {
            return (link: "", text: trimmed)
        }
        if oneWord { return (link: url.absoluteString, text: "") }
        let lines = trimmed.components(separatedBy: .newlines).map { line -> String in
            let words = line.split(separator: " ").map(String.init).filter { !$0.contains("://") }
            return words.joined(separator: " ")
        }
        let rest = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (link: url.absoluteString, text: rest.count > 20 ? rest : "")
    }

    /// Meals you logged that aren't recipes yet, newest first.
    static func withoutRecipe(_ food: [FoodEntry], recipes: [Recipe], limit: Int = 30) -> [FoodEntry] {
        var seen = Set(recipes.map { key($0.name) })
        let newest = food.sorted { $0.date > $1.date }
            .filter { !key($0.name).isEmpty && seen.insert(key($0.name)).inserted }
        return Array(newest.prefix(limit))
    }

    /// One serving, with the numbers you logged.
    static func recipe(from entry: FoodEntry) -> Recipe {
        let recipe = Recipe(name: Leftovers.dish(from: entry.name.trimmingCharacters(in: .whitespacesAndNewlines)),
                            servings: 1, slot: entry.slot)
        recipe.caloriesPerServing = entry.calories
        recipe.proteinPerServing = entry.protein
        recipe.carbsPerServing = entry.carbs
        recipe.fatPerServing = entry.fat
        return recipe
    }

    // MARK: Eating out

    /// "Twice this month", "Last Friday", "In November", or that you wanted to try it.
    static func visitLine(_ visits: [Date], wantToTry: Bool, now: Date, calendar: Calendar = .current) -> String {
        guard let last = visits.max() else { return wantToTry ? "You wanted to try it" : "Not logged yet" }
        let month = visits.filter { calendar.isDate($0, equalTo: now, toGranularity: .month) }.count
        if month == 2 { return "Twice this month" }
        if month > 2 { return "\(month) times this month" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        if days <= 7 { return "Last " + last.formatted(.dateTime.weekday(.wide)) }
        if calendar.isDate(last, equalTo: now, toGranularity: .month) { return "This month" }
        if calendar.isDate(last, equalTo: now, toGranularity: .year) { return "In " + last.formatted(.dateTime.month(.wide)) }
        return "In " + last.formatted(.dateTime.month(.wide).year())
    }

    /// Where you ate last comes first, then places to try, then the rest.
    static func places(_ restaurants: [Restaurant], visits: [UUID: [Date]]) -> [Restaurant] {
        restaurants.sorted { a, b in
            let first: Date = visits[a.id]?.max() ?? .distantPast
            let second: Date = visits[b.id]?.max() ?? .distantPast
            if first != second { return first > second }
            if a.wantToTry != b.wantToTry { return a.wantToTry }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    static func visits(in food: [FoodEntry]) -> [UUID: [Date]] {
        var result: [UUID: [Date]] = [:]
        for entry in food {
            if let id = entry.restaurantID { result[id, default: []].append(entry.date) }
        }
        return result
    }
}
