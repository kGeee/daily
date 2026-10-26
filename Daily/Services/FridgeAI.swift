import Foundation

/// What the AI saw in a photo of your fridge, freezer or pantry.
struct FridgeScan: Decodable {
    struct Item: Decodable, Identifiable {
        var id: String { name + (quantity ?? "") }
        var name: String
        var quantity: String?
        var place: String?
    }
    var items: [Item]
}

/// Dishes you could make mostly from what's at home.
struct FridgeIdeas: Decodable {
    struct Idea: Decodable, Identifiable {
        var id: String { name }
        var name: String
        var why: String
        var uses: [String]
        var missing: [String]?
        var minutes: Double?
        var servings: Double?
        var ingredients: [String]
        var steps: [String]
    }
    var ideas: [Idea]
}

/// A few days of cooking where each dish's extras become the next one.
struct LeftoverChain: Decodable {
    struct Grocery: Decodable, Identifiable {
        var id: String { name }
        var name: String
        var quantity: String?
        var section: String?
    }
    struct Day: Decodable, Identifiable {
        var id: String { dish }
        var dish: String
        /// What you actually do that day, in a line.
        var cook: String
        /// Which earlier extra this dish uses ("Sunday's roast chicken"), if any.
        var usesLeftover: String?
        /// What to set aside for a later dish ("Keep 2 cups rice and 2 thighs").
        var saveForLater: String?
        var minutes: Double?
        var servings: Double?
        var ingredients: [String]
        var steps: [String]
    }
    var summary: String
    var groceries: [Grocery]
    var days: [Day]
}

enum FridgeAI {
    // MARK: Photo → stock

    static func scan(photo: Data) async throws -> FridgeScan {
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "items": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name": ["type": "string", "description": "Plain food name, e.g. 'Greek yogurt', 'Cooked rice'"],
                            "quantity": ["type": "string", "description": "Rough amount if you can tell, e.g. 'half a carton', '3'"],
                            "place": ["type": "string", "enum": ["fridge", "freezer", "pantry"]]
                        ],
                        "required": ["name"]
                    ]
                ]
            ],
            "required": ["items"]
        ]
        let prompt = """
        This is a photo of someone's fridge, freezer or pantry. List the foods and ingredients you can actually \
        identify (skip condiment bottles you can't read, and anything you're guessing at). Use plain names a \
        shopper would use. Say whether each is in the fridge, freezer or pantry from what the photo shows. \
        Containers of cooked food count as items (e.g. 'Leftover pasta').
        """
        return try await AIClient.structured(prompt: prompt, toolName: "save_kitchen_items",
                                             toolDescription: "Save the foods seen in the photo",
                                             schema: schema, as: FridgeScan.self,
                                             images: [ImageTools.forAI(photo) ?? photo])
    }

    // MARK: Ideas from what you have

    private static let recipeProperties: [String: Any] = [
        "minutes": ["type": "number", "description": "Total time in minutes"],
        "servings": ["type": "number"],
        "ingredients": ["type": "array", "items": ["type": "string"],
                        "description": "Quantity first, e.g. '2 cups cooked rice'"],
        "steps": ["type": "array", "items": ["type": "string"], "description": "Short steps in order"]
    ]

    static func ideas(stock: String, wish: String) async throws -> FridgeIdeas {
        var idea = recipeProperties
        idea["name"] = ["type": "string"]
        idea["why"] = ["type": "string", "description": "One short line, e.g. 'Uses up the spinach before it turns'"]
        idea["uses"] = ["type": "array", "items": ["type": "string"], "description": "Kitchen items it uses, by the names given"]
        idea["missing"] = ["type": "array", "items": ["type": "string"],
                           "description": "Anything to buy (keep this to 0–2 items; pantry basics like oil, salt and pepper don't count)"]
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "ideas": [
                    "type": "array",
                    "items": ["type": "object", "properties": idea,
                              "required": ["name", "why", "uses", "ingredients", "steps"]]
                ]
            ],
            "required": ["ideas"]
        ]
        return try await AIClient.structured(prompt: ideasPrompt(stock: stock, wish: wish), toolName: "save_ideas",
                                             toolDescription: "Save the dish ideas", schema: schema,
                                             as: FridgeIdeas.self)
    }

    static func ideasPrompt(stock: String, wish: String) -> String {
        var prompt = """
        Suggest 4 different dishes I can cook mostly from what's in my kitchen. Use the items that need using \
        soonest (listed first) and any leftovers, and turn leftovers into something genuinely different rather \
        than just reheating them. Assume basic oil, salt, pepper and common spices. Keep it to weeknight effort.

        In my kitchen:
        \(stock)
        """
        let w = wish.trimmingCharacters(in: .whitespacesAndNewlines)
        if !w.isEmpty { prompt += "\n\nI'm in the mood for: \(w)" }
        return prompt
    }

    // MARK: Leftover chain

    static func chain(stock: String, days: Int, servings: Int, wish: String) async throws -> LeftoverChain {
        var day = recipeProperties
        day["dish"] = ["type": "string"]
        day["cook"] = ["type": "string", "description": "What you do that day in one line, e.g. 'Roast a tray of chicken thighs and sweet potatoes'"]
        day["usesLeftover"] = ["type": "string", "description": "The earlier extra this dish turns into something new, e.g. 'Sunday's roast chicken'. Empty for the first day."]
        day["saveForLater"] = ["type": "string", "description": "What to set aside for a later day, e.g. 'Keep 3 thighs and half the sweet potatoes'. Empty if nothing."]
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "summary": ["type": "string", "description": "One line on the plan's idea, e.g. 'One roast chicken and a pot of rice carry you to Thursday'"],
                "groceries": [
                    "type": "array",
                    "description": "Everything to buy for the whole plan, combined, NOT counting what's already in the kitchen",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name": ["type": "string"],
                            "quantity": ["type": "string"],
                            "section": ["type": "string", "enum": ["Produce", "Protein", "Dairy", "Pantry", "Frozen", "Other"]]
                        ],
                        "required": ["name"]
                    ]
                ],
                "days": [
                    "type": "array",
                    "description": "Exactly one dinner per day, in order",
                    "items": ["type": "object", "properties": day,
                              "required": ["dish", "cook", "ingredients", "steps"]]
                ]
            ],
            "required": ["summary", "groceries", "days"]
        ]
        return try await AIClient.structured(prompt: chainPrompt(stock: stock, days: days, servings: servings, wish: wish),
                                             toolName: "save_leftover_plan",
                                             toolDescription: "Save the leftover plan and shopping list",
                                             schema: schema, as: LeftoverChain.self, maxTokens: 8000)
    }

    static func chainPrompt(stock: String, days: Int, servings: Int, wish: String) -> String {
        var prompt = """
        Plan \(days) dinners for \(servings) \(servings == 1 ? "person" : "people") that chain together: buy a small \
        set of versatile groceries, cook a base early (a roast, a big batch of grains or beans, a braise, roasted \
        vegetables), and turn the extras into genuinely different dishes later in the week (e.g. roast chicken → \
        chicken tacos → chicken and rice soup from the rest). Each day after the first should use something saved \
        from an earlier day. Say on each day what to set aside for later. Keep later days quick since the base is \
        already cooked, and order things so delicate items are used early. Use what's already in my kitchen first, \
        and only list groceries I still need to buy.
        """
        let s = stock.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt += "\n\nAlready in my kitchen:\n" + (s.isEmpty ? "(nothing listed)" : s)
        let w = wish.trimmingCharacters(in: .whitespacesAndNewlines)
        if !w.isEmpty { prompt += "\n\nPreferences: \(w)" }
        return prompt
    }
}
