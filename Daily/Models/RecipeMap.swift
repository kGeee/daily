import Foundation

/// A recipe drawn as a "recipe map" (the Cooking for Engineers style): ingredients down the left,
/// and each step a box to the right spanning everything it combines, until one final step.
///
/// Stored flat (easy for the AI to produce and to save as JSON on `Recipe.mapJSON`):
/// ingredients and steps have ids, and a step's `inputs` name ingredients or earlier steps.
struct RecipeMap: Codable, Equatable {
    struct Ingredient: Codable, Equatable {
        var id: String
        var text: String
    }

    struct Step: Codable, Equatable {
        var id: String
        var action: String
        var inputs: [String]
    }

    /// Things done before you start that don't combine ingredients ("Preheat oven to 350°F").
    var prep: [String] = []
    var ingredients: [Ingredient] = []
    var steps: [Step] = []

    // MARK: Saving

    static func decode(_ json: String) -> RecipeMap? {
        guard !json.isEmpty, let data = json.data(using: .utf8),
              let map = try? JSONDecoder().decode(RecipeMap.self, from: data),
              map.tree != nil else { return nil }
        return map
    }

    var json: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Layout

    /// One box in the map. Ingredients are leaves in column 0; a step sits one column past its
    /// furthest-right input.
    struct Node: Identifiable, Equatable {
        let id: String
        let text: String
        let children: [Node]
        let column: Int

        var isIngredient: Bool { children.isEmpty }
        /// How many ingredient rows this box spans.
        var rows: Int { isIngredient ? 1 : children.reduce(0) { $0 + $1.rows } }

        /// Empty boxes between a child and its parent (vanilla needs no prep, so it has a blank
        /// next to it before "mash until smooth").
        static func blanks(between child: Node, and parentColumn: Int) -> Int {
            max(0, parentColumn - 1 - child.column)
        }
    }

    /// The map as a tree, or nil if there's nothing to draw. Steps that use no ingredients are dropped,
    /// unknown ids are skipped, loops are cut, ingredients no step uses are added to the final step,
    /// and if several steps end separately they're joined by a final "serve" step.
    var tree: Node? {
        let ingredientText = Dictionary(ingredients.map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
        let stepsByID = Dictionary(steps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var used = Set<String>()

        func build(_ id: String, path: String, visiting: Set<String>) -> Node? {
            if let text = ingredientText[id] {
                used.insert(id)
                return Node(id: path, text: text, children: [], column: 0)
            }
            guard let step = stepsByID[id], !visiting.contains(id) else { return nil }
            let children = step.inputs.enumerated().compactMap { i, input in
                build(input, path: path + "/\(i)", visiting: visiting.union([id]))
            }
            guard !children.isEmpty else { return nil }
            return Node(id: path, text: step.action, children: children,
                        column: (children.map(\.column).max() ?? 0) + 1)
        }

        let consumed = Set(steps.flatMap(\.inputs))
        let ends = steps.filter { !consumed.contains($0.id) }
        var roots = ends.enumerated().compactMap { i, step in build(step.id, path: "\(i)", visiting: []) }
        let leftovers = ingredients.filter { !used.contains($0.id) }
            .enumerated().map { i, item in Node(id: "extra\(i)", text: item.text, children: [], column: 0) }

        if roots.count == 1, let only = roots.first {
            guard !leftovers.isEmpty else { return only }
            return Node(id: only.id, text: only.text, children: only.children + leftovers, column: only.column)
        }
        roots += leftovers
        guard !roots.isEmpty else { return nil }
        return Node(id: "serve", text: "serve", children: roots, column: (roots.map(\.column).max() ?? 0) + 1)
    }
}

extension Recipe {
    var map: RecipeMap? { RecipeMap.decode(mapJSON) }
}
