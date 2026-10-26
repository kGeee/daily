import XCTest
@testable import Daily

private final class Dish: Rankable {
    var feelingRaw = ""
    var rank = 0
    let createdAt: Date
    let rankTitle: String
    var rankSubtitle: String { "" }
    init(_ name: String, created: TimeInterval = 0) {
        rankTitle = name
        createdAt = Date(timeIntervalSince1970: created)
    }
}

final class GenericRankingTests: XCTestCase {
    func testInsertOrdersAndScores() {
        let a = Dish("Tacos"), b = Dish("Curry"), c = Dish("Pasta")
        let all = [a, b, c]
        Ranking.insert(a, feeling: .loved, at: 0, among: all)
        Ranking.insert(b, feeling: .loved, at: 0, among: all)   // Curry beats Tacos
        Ranking.insert(c, feeling: .fine, at: 0, among: all)
        XCTAssertEqual(Ranking.list(all).map(\.rankTitle), ["Curry", "Tacos", "Pasta"])
        let scores = Ranking.scores(all)
        XCTAssertEqual(scores[ObjectIdentifier(b)], 10)
        XCTAssertGreaterThan(scores[ObjectIdentifier(a)] ?? 0, scores[ObjectIdentifier(c)] ?? 0)
    }

    func testRerateMovesBetweenGroupsAndClosesTheGap() {
        let a = Dish("A"), b = Dish("B"), c = Dish("C")
        let all = [a, b, c]
        for d in all { Ranking.insert(d, feeling: .loved, at: 99, among: all) }
        XCTAssertEqual(Ranking.ordered(all, feeling: .loved).map(\.rankTitle), ["A", "B", "C"])
        Ranking.insert(a, feeling: .disliked, at: 0, among: all)
        XCTAssertEqual(Ranking.ordered(all, feeling: .loved).map(\.rankTitle), ["B", "C"])
        XCTAssertEqual(b.rank, 0)
        XCTAssertEqual(a.ratedFeeling, .disliked)
    }

    func testRemoveClearsRating() {
        let a = Dish("A"), b = Dish("B")
        Ranking.insert(a, feeling: .fine, at: 0, among: [a, b])
        Ranking.insert(b, feeling: .fine, at: 0, among: [a, b])
        Ranking.remove(b, among: [a, b])
        XCTAssertNil(b.ratedFeeling)
        XCTAssertEqual(a.rank, 0)
        XCTAssertEqual(Ranking.list([a, b]).count, 1)
    }
}

final class RecipeSearchTests: XCTestCase {
    func testEveryWordMustMatchSomewhere() {
        let fields = ["Chicken nuggets", "Air fryer", "1 lb chicken breast\npanko\nparmesan", "nuggets", "Dinner"]
        XCTAssertTrue(RecipeSearch.matches("chicken", fields: fields))
        XCTAssertTrue(RecipeSearch.matches("PANKO parm", fields: fields))
        XCTAssertFalse(RecipeSearch.matches("chicken beef", fields: fields))
        XCTAssertTrue(RecipeSearch.matches("  ", fields: fields))
    }
}

final class RecipeShareTests: XCTestCase {
    func testShareTextHasEverything() {
        let text = RecipeShare.text(name: "Egg bites", makes: "Makes 12 bites (4 meals) · Breakfast",
                                    ingredients: ["12 eggs", "1 cup cottage cheese"], steps: ["Blend", "Bake 25 min"],
                                    nutrition: "90 cal · 8P 2C 6F", score: 8.75, source: "https://instagram.com/p/x")
        XCTAssertTrue(text.hasPrefix("Egg bites\n"))
        XCTAssertTrue(text.contains("My rating: 8.8/10"))
        XCTAssertTrue(text.contains("• 12 eggs"))
        XCTAssertTrue(text.contains("2. Bake 25 min"))
        XCTAssertTrue(text.contains("Original: https://instagram.com/p/x"))
        XCTAssertTrue(text.hasSuffix("Shared from Daily"))
    }

    func testUnratedHasNoScore() {
        let text = RecipeShare.text(name: "Soup", makes: "Makes 4 servings", ingredients: [], steps: [],
                                    nutrition: nil, score: nil, source: "")
        XCTAssertFalse(text.contains("My rating"))
        XCTAssertFalse(text.contains("Ingredients"))
    }
}

final class TabChoiceTests: XCTestCase {
    func testDefaultsWhenNothingSaved() {
        XCTAssertEqual(AppTab.parse(""), [.today, .food, .gym, .week])
        XCTAssertEqual(AppTab.parse("nonsense,junk"), AppTab.standard)
        XCTAssertEqual(AppTab.gym.title, "Train")
    }

    func testKeepsFixedOrderAndAtMostFour() {
        XCTAssertEqual(AppTab.parse("focus,today,recipes"), [.today, .recipes, .focus])
        XCTAssertEqual(AppTab.parse("focus,month,journal,restaurants,recipes,food,gym").count, 4)
        // An old five-tab choice keeps its first four.
        XCTAssertEqual(AppTab.parse("today,commute,gym,food,focus"), [.today, .commute, .food, .gym])
    }

    func testToggleRespectsLimits() {
        let full = AppTab.standard
        XCTAssertEqual(AppTab.toggled(.recipes, in: full), full, "can't add a fifth")
        let three = AppTab.toggled(.gym, in: full)
        XCTAssertFalse(three.contains(.gym))
        XCTAssertEqual(AppTab.toggled(.recipes, in: three), [.today, .food, .recipes, .week])
        XCTAssertEqual(AppTab.toggled(.today, in: [.today]), [.today], "can't remove the last one")
    }

    func testPlusSitsInTheMiddle() {
        XCTAssertEqual(AppTab.leftCount(4), 2)
        XCTAssertEqual(AppTab.leftCount(3), 2)
        XCTAssertEqual(AppTab.leftCount(1), 1)
    }

    func testRoundTrip() {
        let tabs: [AppTab] = [.today, .food, .journal]
        XCTAssertEqual(AppTab.parse(AppTab.encode(tabs)), tabs)
    }
}
