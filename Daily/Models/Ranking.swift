import Foundation

/// Anything you can rate Beli-style: pick a feeling, then compare to find its place in that group.
/// Restaurants and recipes both use it; the score comes from the position (see `RestaurantRanking.score`).
protocol Rankable: AnyObject {
    var feelingRaw: String { get set }
    var rank: Int { get set }
    var createdAt: Date { get }
    /// Shown on the "which did you like more?" cards.
    var rankTitle: String { get }
    var rankSubtitle: String { get }
}

extension Rankable {
    var ratedFeeling: RestaurantFeeling? { RestaurantFeeling(rawValue: feelingRaw) }
}

extension Recipe: Rankable {
    var rankTitle: String { name }
    var rankSubtitle: String { cardLine }
}

/// The ranking rules for any `Rankable` list.
enum Ranking {
    static func ordered<T: Rankable>(_ items: [T], feeling: RestaurantFeeling) -> [T] {
        items.filter { $0.feelingRaw == feeling.rawValue }
            .sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.createdAt < $1.createdAt }
    }

    /// Everything rated, best first.
    static func list<T: Rankable>(_ items: [T]) -> [T] {
        RestaurantFeeling.allCases.flatMap { ordered(items, feeling: $0) }
    }

    /// Score for every rated item, by identity.
    static func scores<T: Rankable>(_ items: [T]) -> [ObjectIdentifier: Double] {
        var result: [ObjectIdentifier: Double] = [:]
        for feeling in RestaurantFeeling.allCases {
            let group = ordered(items, feeling: feeling)
            for (i, item) in group.enumerated() {
                result[ObjectIdentifier(item)] = RestaurantRanking.score(position: i, count: group.count, feeling: feeling)
            }
        }
        return result
    }

    /// Puts `item` into its feeling group at `position`, renumbering the group.
    static func insert<T: Rankable>(_ item: T, feeling: RestaurantFeeling, at position: Int, among all: [T]) {
        remove(item, among: all)
        var group = ordered(all.filter { $0 !== item }, feeling: feeling)
        group.insert(item, at: min(max(position, 0), group.count))
        item.feelingRaw = feeling.rawValue
        for (i, other) in group.enumerated() { other.rank = i }
    }

    /// Takes an item out of its group (to rate it again or clear its rating), closing the gap.
    static func remove<T: Rankable>(_ item: T, among all: [T]) {
        guard let feeling = item.ratedFeeling else { return }
        let rest = ordered(all.filter { $0 !== item }, feeling: feeling)
        for (i, other) in rest.enumerated() { other.rank = i }
        item.feelingRaw = ""
        item.rank = 0
    }
}

/// Recipe search: every word you type has to appear somewhere in the recipe.
enum RecipeSearch {
    static func matches(_ query: String, fields: [String]) -> Bool {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return true }
        let haystack = fields.joined(separator: " ").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }

    static func fields(of recipe: Recipe) -> [String] {
        [recipe.name, recipe.note, recipe.ingredientsRaw, recipe.yieldUnit, recipe.slot.title,
         recipe.creatorName, recipe.creatorHandle]
    }
}

/// A recipe as plain text, for Messages, Notes or another Daily (its importer reads this back in).
enum RecipeShare {
    static func text(name: String, makes: String, ingredients: [String], steps: [String],
                     nutrition: String?, score: Double?, source: String, credit: String? = nil) -> String {
        var lines: [String] = [name]
        if let credit, !credit.isEmpty { lines.append(credit) }
        var meta = [makes]
        if let score { meta.append("My rating: " + String(format: "%.1f", score) + "/10") }
        lines.append(meta.joined(separator: " · "))
        if let nutrition { lines.append("Per serving: " + nutrition) }
        if !ingredients.isEmpty {
            lines.append("")
            lines.append("Ingredients")
            lines += ingredients.map { "• " + $0 }
        }
        if !steps.isEmpty {
            lines.append("")
            lines.append("Steps")
            lines += steps.enumerated().map { "\($0.offset + 1). " + $0.element }
        }
        if !source.isEmpty {
            lines.append("")
            lines.append("Original: " + source)
        }
        lines.append("")
        lines.append("Shared from Daily")
        return lines.joined(separator: "\n")
    }

    static func text(for recipe: Recipe, score: Double?) -> String {
        text(name: recipe.name, makes: recipe.makesLine, ingredients: recipe.ingredients, steps: recipe.steps,
             nutrition: recipe.macroLine, score: score, source: recipe.sourceURL,
             credit: recipe.credit.map(Creators.creditLine))
    }
}
