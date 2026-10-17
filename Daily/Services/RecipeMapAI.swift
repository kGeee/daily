import Foundation

/// Asks the AI to lay a recipe out as a `RecipeMap`.
enum RecipeMapAI {
    static func build(name: String, ingredients: [String], steps: [String]) async throws -> RecipeMap {
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "prep": [
                    "type": "array", "items": ["type": "string"],
                    "description": "Setup that combines no ingredients, in order, e.g. 'Preheat oven to 350°F (175°C)', 'Grease a loaf pan'"
                ],
                "ingredients": [
                    "type": "array",
                    "description": "Every ingredient once, in the order it's first used",
                    "items": [
                        "type": "object",
                        "properties": [
                            "id": ["type": "string", "description": "Short id like i1"],
                            "text": ["type": "string", "description": "Quantity and ingredient, e.g. '2 large ripe bananas'"]
                        ],
                        "required": ["id", "text"]
                    ]
                ],
                "steps": [
                    "type": "array",
                    "description": "Every step in cooking order. Exactly one step (the last) is not an input to any other.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "id": ["type": "string", "description": "Short id like s1"],
                            "action": ["type": "string",
                                       "description": "A few words, verb first, with time or temperature if any, e.g. 'mash', 'whisk', 'bake 350°F 55 min'"],
                            "inputs": ["type": "array", "items": ["type": "string"],
                                       "description": "Ids of the ingredients and earlier steps this step works on"]
                        ],
                        "required": ["id", "action", "inputs"]
                    ]
                ]
            ],
            "required": ["prep", "ingredients", "steps"]
        ]
        return try await AIClient.structured(prompt: prompt(name: name, ingredients: ingredients, steps: steps),
                                             toolName: "save_recipe_map",
                                             toolDescription: "Save the recipe as a map of ingredients and steps",
                                             schema: schema, as: RecipeMap.self)
    }

    static func prompt(name: String, ingredients: [String], steps: [String]) -> String {
        """
        Turn this recipe into a recipe map, the "Cooking for Engineers" style: each ingredient is a leaf, \
        and each step combines ingredients and/or earlier steps until a single final step. \
        Use a separate step when one ingredient is prepared on its own first (e.g. 'melt' the butter, \
        'lightly beat' the eggs), then a step that combines them. Give a step only the inputs it really \
        works on, so independent mixtures (wet and dry) stay separate until they're combined. \
        Steps after combining (bake, rest, cool) each take the previous step as their only input. \
        Keep action labels short. Put oven preheating and pan prep in prep, not steps.

        Recipe: \(name)
        Ingredients:
        \(ingredients.joined(separator: "\n"))
        Steps:
        \(steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        """
    }
}
