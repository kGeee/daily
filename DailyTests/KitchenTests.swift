import XCTest
@testable import Daily

final class KitchenTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)
    private func day(_ d: Int, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 10, day: d, hour: hour))!
    }

    func testShelfLife() {
        XCTAssertEqual(Fridge.shelfLifeDays(name: "Ground turkey", place: .fridge, isLeftover: false), 2)
        XCTAssertEqual(Fridge.shelfLifeDays(name: "Chicken thighs", place: .fridge, isLeftover: false), 3)
        XCTAssertEqual(Fridge.shelfLifeDays(name: "Baby spinach", place: .fridge, isLeftover: false), 5)
        XCTAssertEqual(Fridge.shelfLifeDays(name: "Roast chicken", place: .fridge, isLeftover: true), 4)
        XCTAssertEqual(Fridge.shelfLifeDays(name: "Chicken thighs", place: .freezer, isLeftover: false), 90)
        XCTAssertNil(Fridge.shelfLifeDays(name: "Rice", place: .pantry, isLeftover: false))
    }

    func testStatus() {
        let now = day(25, hour: 20)
        XCTAssertEqual(Fridge.status(useBy: day(24), now: now, calendar: cal), .expired)
        XCTAssertEqual(Fridge.status(useBy: day(25, hour: 0), now: now, calendar: cal), .today)
        XCTAssertEqual(Fridge.status(useBy: day(27), now: now, calendar: cal), .soon)
        XCTAssertEqual(Fridge.status(useBy: day(29), now: now, calendar: cal), .fresh)
        XCTAssertEqual(Fridge.status(useBy: nil, now: now, calendar: cal), .keeps)
    }

    func testDefaultUseByStartsFromTheDayAdded() {
        let useBy = Fridge.defaultUseBy(name: "Leftover chili", place: .fridge, isLeftover: true, from: day(25, hour: 21), calendar: cal)
        XCTAssertEqual(useBy, cal.date(from: DateComponents(year: 2026, month: 10, day: 29)))
    }

    func testPlaceFromStoreSection() {
        XCTAssertEqual(FridgePlace.forSection("Frozen"), .freezer)
        XCTAssertEqual(FridgePlace.forSection("Pantry"), .pantry)
        XCTAssertEqual(FridgePlace.forSection("Produce"), .fridge)
    }

    func testNameMatching() {
        XCTAssertEqual(Fridge.key("Tomatoes"), "tomato")
        XCTAssertEqual(Fridge.key("Eggs"), "egg")
        XCTAssertTrue(Fridge.have("chicken thighs", in: ["Chicken thigh"]))
        XCTAssertTrue(Fridge.have("Cooked rice", in: ["rice"]))
        XCTAssertFalse(Fridge.have("Lime", in: ["Lemon"]))
    }

    func testToBuySkipsWhatYouHaveAndDuplicates() {
        let buy = Fridge.toBuy(["Chicken thighs", "Rice", "Limes", "limes", "Cilantro", "Tortillas"],
                               stock: ["rice", "Cilantro"], alreadyListed: ["Tortillas"])
        XCTAssertEqual(buy, ["Chicken thighs", "Limes"])
    }

    func testPromptsMentionStockAndChaining() {
        let p = FridgeAI.chainPrompt(stock: "Cooked rice · leftover · fridge", days: 4, servings: 2, wish: "no pork")
        XCTAssertTrue(p.contains("4 dinners for 2 people"))
        XCTAssertTrue(p.contains("Cooked rice"))
        XCTAssertTrue(p.contains("no pork"))
        XCTAssertTrue(FridgeAI.chainPrompt(stock: "", days: 3, servings: 1, wish: "").contains("(nothing listed)"))
        XCTAssertTrue(FridgeAI.ideasPrompt(stock: "Spinach", wish: "").contains("Spinach"))
    }
}
