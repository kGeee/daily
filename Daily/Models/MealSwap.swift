import Foundation

/// Swapping a planned meal for something you can make now, from your saved recipes and what's in the
/// kitchen. No AI.
enum MealSwap {
    struct Stock: Equatable {
        var name: String
        var status: Fridge.Status
        var isLeftover: Bool = false
    }

    struct Source: Equatable {
        var name: String
        /// Ingredient lines as saved: "2 lb chicken thighs".
        var ingredients: [String]
    }

    struct Option: Identifiable, Equatable {
        var title: String
        /// What you'd need to buy.
        var missing: [String] = []
        /// Something at home that should be used soon.
        var useSoon: String? = nil
        var isLeftover = false
        /// The recipe has no ingredients saved, so there's nothing to compare.
        var unknown = false
        var id: String { title }
        var haveAll: Bool { !unknown && missing.isEmpty }
    }

    private static let units: Set<String> = [
        "lb", "lbs", "oz", "g", "kg", "ml", "l", "cup", "cups", "tbsp", "tsp", "tablespoon", "tablespoons",
        "teaspoon", "teaspoons", "pound", "pounds", "ounce", "ounces", "clove", "cloves", "can", "cans",
        "bunch", "head", "heads", "bag", "box", "pinch", "handful", "slice", "slices", "large", "small", "medium", "of"
    ]
    /// Nobody writes these on a kitchen list, so they never count as missing.
    private static let basics: Set<String> = [
        "salt", "pepper", "black pepper", "salt and pepper", "water", "oil", "olive oil", "vegetable oil", "cooking spray"
    ]

    /// "2 lb chicken thighs, trimmed" → "chicken thighs".
    static func core(_ line: String) -> String {
        let head = line.split(whereSeparator: { $0 == "," || $0 == "(" }).first.map(String.init) ?? line
        var words = head.lowercased().split(separator: " ").map(String.init)
        while let first = words.first,
              words.count > 1,
              first.contains(where: { $0.isNumber }) || units.contains(first.trimmingCharacters(in: .punctuationCharacters)) {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    /// Leftovers first, then what you can make right now (food to use soon at the top), then the fewest
    /// things to buy.
    static func options(recipes: [Source], stock: [Stock]) -> [Option] {
        let usable = stock.filter { $0.status != .expired }
        let raw = usable.filter { !$0.isLeftover }
        let names = raw.map(\.name)
        let soon = raw.filter { $0.status <= .soon }

        var seen = Set<String>()
        let leftovers = usable.filter { $0.isLeftover && seen.insert($0.name).inserted }
            .map { Option(title: $0.name, useSoon: $0.status <= .soon ? $0.name : nil, isLeftover: true) }

        let made = recipes.map { recipe -> Option in
            let needs = recipe.ingredients.map(core).filter { !$0.isEmpty && !basics.contains($0) }
            guard !needs.isEmpty else { return Option(title: recipe.name, unknown: true) }
            let missing = needs.filter { !Fridge.have($0, in: names) }
            let rescue = soon.first { item in needs.contains { Fridge.have($0, in: [item.name]) } }
            return Option(title: recipe.name, missing: missing, useSoon: rescue?.name)
        }
        .filter { seen.insert($0.title).inserted }
        .sorted { a, b in
            if a.unknown != b.unknown { return b.unknown }
            if a.missing.count != b.missing.count { return a.missing.count < b.missing.count }
            if (a.useSoon != nil) != (b.useSoon != nil) { return a.useSoon != nil }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        return leftovers + made
    }
}

/// Servings you made but didn't eat. They sit in the kitchen as a `FridgeItem` and become the next lunch.
enum Leftovers {
    static let prefix = "Leftover "

    static func name(for dish: String) -> String { dish.hasPrefix(prefix) ? dish : prefix + dish }

    /// The dish a leftover came from, so its recipe's nutrition can be used.
    static func dish(from title: String) -> String {
        title.hasPrefix(prefix) ? String(title.dropFirst(prefix.count)) : title
    }

    static func quantity(_ servings: Int) -> String { servings == 1 ? "1 serving" : "\(servings) servings" }

    /// "3 servings" → 3. Anything else you typed ("500 g", "half a pot") counts as one.
    static func servings(in quantity: String) -> Int {
        guard quantity.lowercased().contains("serving") else { return 1 }
        let digits = quantity.drop { !$0.isNumber }.prefix { $0.isNumber }
        return max(Int(digits) ?? 1, 1)
    }
}
