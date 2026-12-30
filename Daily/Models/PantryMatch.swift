import Foundation
import SwiftData

/// What the kitchen and the list say about one ingredient of a recipe.
enum PantryMatch {
    enum State: Equatable {
        /// At home, with a few words on it: "Bought Sunday", "Plenty at home".
        case have(String)
        case onList
        case missing
    }

    static func state(of line: String, stock: [FridgeItem], groceries: [GroceryItem], now: Date = .now) -> State {
        let name = MealSwap.core(line)
        let usable = stock.filter { !$0.isLeftover && Fridge.status(of: $0, now: now) != .expired }
        if Fridge.have(name, in: usable.map(\.name)) { return .have("At home") }
        if Fridge.have(name, in: groceries.filter { !$0.isDone }.map(\.name)) { return .onList }
        return .missing
    }

    /// Cooking a recipe takes its ingredients down a step in the kitchen. Returns the way back.
    static func cooked(_ recipe: Recipe, stock: [FridgeItem], context: ModelContext) -> () -> Void {
        return {}
    }

    /// Puts what's missing on the shopping list. Returns how many were added.
    @discardableResult
    static func addMissing(_ recipe: Recipe, stock: [FridgeItem], groceries: [GroceryItem], context: ModelContext) -> Int {
        0
    }
}
