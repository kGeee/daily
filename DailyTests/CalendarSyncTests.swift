import XCTest
import EventKit
@testable import Daily

final class CalendarSyncTests: XCTestCase {
    private let cal = Calendar.current
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    func testCategoryFromTitle() {
        XCTAssertEqual(CalendarBlocks.category(for: "Dinner with Sam"), .food)
        XCTAssertEqual(CalendarBlocks.category(for: "Flight to JFK"), .commute)
        XCTAssertEqual(CalendarBlocks.category(for: "Team standup"), .work)
        XCTAssertEqual(CalendarBlocks.category(for: "Yoga"), .gym)
        XCTAssertEqual(CalendarBlocks.category(for: "Dentist"), .general)
    }

    func testBlocksClipToTheDayAndSkipAllDay() {
        let items = [
            CalendarItem(id: "a", title: "Dinner with Sam", start: at(26, 19), end: at(26, 21), isAllDay: false,
                         location: "Nopa", calendarTitle: "Home"),
            CalendarItem(id: "b", title: "Red-eye", start: at(25, 22), end: at(26, 6), isAllDay: false,
                         location: "", calendarTitle: "Travel"),
            CalendarItem(id: "c", title: "Mom's birthday", start: at(26, 0), end: at(27, 0), isAllDay: true,
                         location: "", calendarTitle: "Birthdays"),
            CalendarItem(id: "d", title: "Tomorrow", start: at(27, 9), end: at(27, 10), isAllDay: false,
                         location: "", calendarTitle: "Home")
        ]
        let blocks = CalendarBlocks.blocks(items, on: at(26, 12))
        XCTAssertEqual(blocks.map(\.title), ["Dinner with Sam", "Red-eye"])
        XCTAssertEqual(blocks[0].subtitle, "Nopa")
        XCTAssertEqual(blocks[0].calendarTitle, "Home")
        XCTAssertEqual(blocks[1].start, cal.startOfDay(for: at(26, 12)))
        XCTAssertEqual(blocks[1].end, at(26, 6))
        XCTAssertEqual(blocks[1].subtitle, "Travel")
        XCTAssertEqual(CalendarBlocks.allDay(items, on: at(26, 12)), ["Mom's birthday"])
        XCTAssertEqual(CalendarBlocks.allDay(items, on: at(27, 12)), [])
    }

    func testSignatureIsStableAndNoticesChanges() {
        let a = CalendarPush.signature(title: "Run", note: "", location: "", start: at(26, 7), minutes: 30, repeats: "weekly")
        XCTAssertEqual(a, CalendarPush.signature(title: "Run", note: "", location: "", start: at(26, 7), minutes: 30, repeats: "weekly"))
        XCTAssertNotEqual(a, CalendarPush.signature(title: "Run", note: "", location: "", start: at(26, 7), minutes: 45, repeats: "weekly"))
    }

    func testLinkRoundTrip() {
        let id = UUID()
        let url = CalendarPush.url(id: id, signature: "abc123")
        let parsed = CalendarPush.parse(url)
        XCTAssertEqual(parsed?.id, id.uuidString)
        XCTAssertEqual(parsed?.signature, "abc123")
        XCTAssertNil(CalendarPush.parse(URL(string: "https://example.com/event/1")))
        XCTAssertNil(CalendarPush.parse(nil))
    }

    func testWindow() {
        XCTAssertTrue(CalendarPush.inWindow(start: at(26, 9), repeats: .none, from: at(1, 0), to: at(30, 0)))
        XCTAssertFalse(CalendarPush.inWindow(start: at(1, 9), repeats: .none, from: at(10, 0), to: at(30, 0)))
        XCTAssertTrue(CalendarPush.inWindow(start: at(1, 9), repeats: .weekly, from: at(10, 0), to: at(30, 0)))
        XCTAssertFalse(CalendarPush.inWindow(start: at(31, 9), repeats: .weekly, from: at(10, 0), to: at(30, 0)))
    }

    func testRepeatRules() {
        XCTAssertNil(CalendarPush.rule(for: .none))
        XCTAssertEqual(CalendarPush.rule(for: .biweekly)?.frequency, .weekly)
        XCTAssertEqual(CalendarPush.rule(for: .biweekly)?.interval, 2)
        XCTAssertEqual(CalendarPush.rule(for: .monthly)?.frequency, .monthly)
        XCTAssertEqual(CalendarPush.rule(for: .weekdays)?.daysOfTheWeek?.count, 5)
    }

    func testSettingsSummary() {
        XCTAssertEqual(SettingsSummary.calendars(show: false, push: false), "Off")
        XCTAssertEqual(SettingsSummary.calendars(show: true, push: false), "Showing your events")
    }
}
