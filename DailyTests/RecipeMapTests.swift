import XCTest
@testable import Daily

final class RecipeMapTests: XCTestCase {
    /// Banana nut bread, laid out like the Cooking for Engineers card.
    private var bananaBread: RecipeMap {
        RecipeMap(
            prep: ["Butter and flour a loaf pan", "Preheat oven to 350°F (175°C)"],
            ingredients: [
                .init(id: "bananas", text: "2 large ripe bananas"),
                .init(id: "butter", text: "6 Tbs. butter"),
                .init(id: "vanilla", text: "1 tsp. vanilla extract"),
                .init(id: "eggs", text: "2 large eggs"),
                .init(id: "flour", text: "1-1/3 cups flour"),
                .init(id: "sugar", text: "2/3 cup sugar"),
                .init(id: "soda", text: "1/2 tsp. baking soda"),
                .init(id: "powder", text: "1/4 tsp. baking powder"),
                .init(id: "salt", text: "1/2 tsp. salt"),
                .init(id: "walnuts", text: "1/2 cup chopped walnuts")
            ],
            steps: [
                .init(id: "mash", action: "mash", inputs: ["bananas"]),
                .init(id: "melt", action: "melt", inputs: ["butter"]),
                .init(id: "beat", action: "lightly beat", inputs: ["eggs"]),
                .init(id: "wet", action: "mash until smooth", inputs: ["mash", "melt", "vanilla", "beat"]),
                .init(id: "dry", action: "whisk", inputs: ["flour", "sugar", "soda", "powder", "salt", "walnuts"]),
                .init(id: "fold", action: "fold", inputs: ["wet", "dry"]),
                .init(id: "bake", action: "bake 350°F 55 min", inputs: ["fold"]),
                .init(id: "cool1", action: "cool 10 min in pan", inputs: ["bake"]),
                .init(id: "cool2", action: "cool on wire rack", inputs: ["cool1"])
            ])
    }

    func testColumnsMatchTheCard() throws {
        let root = try XCTUnwrap(bananaBread.tree)
        XCTAssertEqual(root.text, "cool on wire rack")
        XCTAssertEqual(root.column, 6)
        XCTAssertEqual(root.rows, 10)

        let fold = root.children[0].children[0].children[0]
        XCTAssertEqual(fold.text, "fold")
        XCTAssertEqual(fold.column, 3)
        let wet = fold.children[0], dry = fold.children[1]
        XCTAssertEqual(wet.column, 2)
        XCTAssertEqual(dry.column, 1)
        // The whisk group gets one blank before "fold"; vanilla gets one before "mash until smooth".
        XCTAssertEqual(RecipeMap.Node.blanks(between: dry, and: fold.column), 1)
        let vanilla = wet.children[2]
        XCTAssertEqual(vanilla.text, "1 tsp. vanilla extract")
        XCTAssertEqual(RecipeMap.Node.blanks(between: vanilla, and: wet.column), 1)
        XCTAssertEqual(RecipeMap.Node.blanks(between: wet.children[0], and: wet.column), 0)
    }

    func testSavesAndLoads() {
        let map = bananaBread
        XCTAssertEqual(RecipeMap.decode(map.json), map)
        XCTAssertNil(RecipeMap.decode(""))
        XCTAssertNil(RecipeMap.decode("not json"))
    }

    func testUnusedIngredientsJoinTheFinalStep() throws {
        let map = RecipeMap(ingredients: [.init(id: "a", text: "rice"), .init(id: "b", text: "salt to taste")],
                            steps: [.init(id: "s", action: "cook", inputs: ["a"])])
        let root = try XCTUnwrap(map.tree)
        XCTAssertEqual(root.children.map(\.text), ["rice", "salt to taste"])
    }

    func testSeparateEndsAreServedTogether() throws {
        let map = RecipeMap(ingredients: [.init(id: "a", text: "pasta"), .init(id: "b", text: "tomatoes")],
                            steps: [.init(id: "s1", action: "boil", inputs: ["a"]),
                                    .init(id: "s2", action: "simmer", inputs: ["b"])])
        let root = try XCTUnwrap(map.tree)
        XCTAssertEqual(root.text, "serve")
        XCTAssertEqual(root.column, 2)
        XCTAssertEqual(root.rows, 2)
    }

    func testBadInputsAreSkippedAndLoopsCut() throws {
        let map = RecipeMap(ingredients: [.init(id: "a", text: "eggs")],
                            steps: [.init(id: "s1", action: "beat", inputs: ["a", "missing", "s2"]),
                                    .init(id: "s2", action: "cook", inputs: ["s1"])])
        // Every step feeds another, so nothing ends: the ingredient is still shown.
        let root = try XCTUnwrap(map.tree)
        XCTAssertEqual(root.rows, 1)
        XCTAssertNil(RecipeMap(ingredients: [], steps: [.init(id: "s", action: "rest", inputs: [])]).tree)
    }
}
