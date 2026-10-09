import XCTest
@testable import Daily

final class AddMenuTests: XCTestCase {
    func testCurrentTabGroupComesFirst() {
        XCTAssertEqual(AddGroup.ordered(for: .gym).first, .gym)
        XCTAssertEqual(AddGroup.ordered(for: .recipes).first, .food)
        XCTAssertEqual(AddGroup.ordered(for: .restaurants).first, .food)
        XCTAssertEqual(AddGroup.ordered(for: .commute).first, .plan)
        XCTAssertEqual(AddGroup.ordered(for: .focus).first, .focus)
    }

    func testEveryGroupShownOnce() {
        for tab in AppTab.allCases {
            let groups = AddGroup.ordered(for: tab)
            XCTAssertEqual(groups.count, AddGroup.allCases.count)
            XCTAssertEqual(Set(groups), Set(AddGroup.allCases))
        }
    }

    func testOtherGroupsKeepUsualOrder() {
        XCTAssertEqual(AddGroup.ordered(for: .journal), [.journal, .plan, .food, .gym, .focus])
        XCTAssertEqual(AddGroup.ordered(for: .today), AddGroup.allCases)
    }

    func testSuggestedMealByTime() {
        let cal = Calendar(identifier: .gregorian)
        func at(_ h: Int, _ m: Int = 0) -> MealSlot {
            let date = cal.date(from: DateComponents(year: 2026, month: 10, day: 8, hour: h, minute: m))!
            return MealSlot.suggested(at: date, calendar: cal)
        }
        XCTAssertEqual(at(7), .breakfast)
        XCTAssertEqual(at(10, 29), .breakfast)
        XCTAssertEqual(at(10, 30), .lunch)
        XCTAssertEqual(at(13), .lunch)
        XCTAssertEqual(at(16), .snack)
        XCTAssertEqual(at(19), .dinner)
        XCTAssertEqual(at(22), .snack)
        XCTAssertEqual(at(2), .snack)
    }
}
