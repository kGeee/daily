import XCTest
@testable import Daily

final class OneThingTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }

    /// Minutes count from the start of a made-up day: work 0–390, lunch at 210, gym 420–505, train 525–555, dinner 600.
    private func item(_ id: String, _ kind: OneThing.Kind, _ start: Double, _ end: Double,
                      leaveBy: Double? = nil, done: Bool = false) -> OneThing.Item {
        OneThing.Item(id: id, title: id.capitalized, start: at(start), end: at(end), leaveBy: leaveBy.map { at($0) },
                      kind: kind, symbol: "circle", done: done)
    }

    private func day(done: Set<String> = [], extra: [OneThing.Item] = []) -> [OneThing.Item] {
        [
            item("wake", .quiet, -120, -90),
            item("work", .work, 0, 390, done: done.contains("work")),
            item("lunch", .meal, 210, 240, done: done.contains("lunch")),
            item("gym", .workout, 420, 505, done: done.contains("gym")),
            item("train", .ride, 525, 555, leaveBy: 513, done: done.contains("train")),
            item("dinner", .meal, 600, 630, done: done.contains("dinner")),
            item("wind", .quiet, 840, 870)
        ] + extra
    }

    private func bigID(_ spot: OneThing.Spot) -> String? {
        switch spot.big {
        case .task(let item), .on(let item): return item.id
        case .free: return "free"
        case .dayDone: return "done"
        }
    }

    func testWorkHoldsTheSpotUntilFifteenMinutesBeforeLunch() {
        let early = OneThing.spot(at: at(194), items: day())
        XCTAssertEqual(bigID(early), "work")
        XCTAssertEqual(early.line, .next(day()[2]))
        let due = OneThing.spot(at: at(195), items: day())
        XCTAssertEqual(due.big, .task(day()[2]))
        XCTAssertEqual(due.line, .now(day()[1]))
    }

    func testFinishingLunchGoesBackToWork() {
        let spot = OneThing.spot(at: at(215), items: day(done: ["lunch"]))
        XCTAssertEqual(bigID(spot), "work")
        guard case .next(let next)? = spot.line else { return XCTFail("Expected what's next") }
        XCTAssertEqual(next.id, "gym")
    }

    func testMeetingOverLunchKeepsTheSpotAndLunchWaits() {
        let meeting = item("review", .event, 200, 245)
        let spot = OneThing.spot(at: at(212), items: day(extra: [meeting]))
        XCTAssertEqual(spot.big, .on(meeting))
        XCTAssertEqual(spot.line, .waiting(day()[2]))
        // Once the meeting ends, lunch gets the page.
        XCTAssertEqual(bigID(OneThing.spot(at: at(246), items: day(extra: [meeting]))), "lunch")
    }

    func testRideKeepsTheSpotWhileDinnerWaits() {
        let late = item("train2", .ride, 580, 610, leaveBy: 570)
        let spot = OneThing.spot(at: at(590), items: day(done: ["lunch", "gym", "train"], extra: [late]))
        XCTAssertEqual(spot.big, .on(late))
        XCTAssertEqual(spot.line, .waiting(day()[5]))
    }

    func testFreeTimeCountsDownToWhenYouLeave() {
        let spot = OneThing.spot(at: at(510), items: day(done: ["lunch", "gym"]))
        XCTAssertEqual(spot.big, .free(until: at(513)))
    }

    func testWalkingToTheTrainAlreadyShowsTheRide() {
        let spot = OneThing.spot(at: at(515), items: day(done: ["lunch", "gym"]))
        XCTAssertEqual(bigID(spot), "train")
        guard case .next(let next)? = spot.line else { return XCTFail("Expected what's next") }
        XCTAssertEqual(next.id, "dinner")
    }

    func testForgottenLunchGivesWayToTheGymAndThenStopsAsking() {
        XCTAssertEqual(bigID(OneThing.spot(at: at(380), items: day())), "lunch")
        XCTAssertEqual(bigID(OneThing.spot(at: at(406), items: day())), "gym")
    }

    func testDayIsDoneAfterDinner() {
        let spot = OneThing.spot(at: at(640), items: day(done: ["lunch", "gym", "dinner"]))
        XCTAssertEqual(spot.big, .dayDone)
        XCTAssertNil(spot.line)
        let call = item("call", .event, 700, 730)
        XCTAssertEqual(OneThing.spot(at: at(640), items: day(done: ["lunch", "gym", "dinner"], extra: [call])).line, .next(call))
    }

    func testNextRideSkipsOnesThatLeft() {
        XCTAssertEqual(OneThing.nextRide(at: at(100), items: day())?.id, "train")
        XCTAssertNil(OneThing.nextRide(at: at(530), items: day()))
    }

    func testSlicesFollowTheDay() {
        func slice(_ minute: Double, workout: Bool = true, finished: Bool = false) -> Int {
            OneThing.slice(at: at(minute), workStart: at(0), lunch: at(210), dinner: at(600),
                           workout: workout ? (start: at(420), end: at(505)) : nil, finished: finished)
        }
        XCTAssertEqual([-10, 60, 200, 300, 410, 560].map { slice($0) }, [0, 1, 2, 3, 4, 5])
        XCTAssertEqual([-10, 60, 200, 300, 450, 590].map { slice($0, workout: false) }, [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(slice(640, finished: true), 6)
    }

    func testYourOwnEventsAreNeverMealsOrRides() {
        var block = TimelineBlock(id: "cal-1", start: base, title: "Dinner with Sam", category: .food, symbol: "fork.knife")
        block.calendarTitle = "Home"
        XCTAssertEqual(OneThing.kind(of: block), .event)
        let lunch = TimelineBlock(id: "lunch", start: base, title: "Lunch", category: .food, symbol: "fork.knife")
        XCTAssertEqual(OneThing.kind(of: lunch), .meal)
    }
}

final class MealSwapTests: XCTestCase {
    func testCoreDropsAmountsAndNotes() {
        XCTAssertEqual(MealSwap.core("2 lb chicken thighs, trimmed"), "chicken thighs")
        XCTAssertEqual(MealSwap.core("1 can of black beans"), "black beans")
        XCTAssertEqual(MealSwap.core("½ cup rice (dry)"), "rice")
        XCTAssertEqual(MealSwap.core("Salt"), "salt")
    }

    func testLeftoversThenReadyThenFewestToBuy() {
        let recipes = [
            MealSwap.Source(name: "Tacos", ingredients: ["1 lb ground beef", "8 tortillas", "2 limes"]),
            MealSwap.Source(name: "Eggs on toast", ingredients: ["2 eggs", "2 slices bread"]),
            MealSwap.Source(name: "Chicken bowl", ingredients: ["2 lb chicken thighs", "1 cup rice", "1 bag spinach", "salt"]),
            MealSwap.Source(name: "Salmon", ingredients: ["2 salmon fillets", "1 cup rice"]),
            MealSwap.Source(name: "Mystery", ingredients: [])
        ]
        let stock = [
            MealSwap.Stock(name: "Chicken thighs", status: .fresh),
            MealSwap.Stock(name: "Rice", status: .keeps),
            MealSwap.Stock(name: "Spinach", status: .soon),
            MealSwap.Stock(name: "Salmon", status: .fresh),
            MealSwap.Stock(name: "Eggs", status: .fresh),
            MealSwap.Stock(name: "Leftover chili", status: .fresh, isLeftover: true)
        ]
        let options = MealSwap.options(recipes: recipes, stock: stock)
        XCTAssertEqual(options.map(\.title), ["Leftover chili", "Chicken bowl", "Salmon", "Eggs on toast", "Tacos", "Mystery"])
        XCTAssertEqual(options[1].useSoon, "Spinach")
        XCTAssertTrue(options[1].haveAll)
        XCTAssertEqual(options[3].missing, ["bread"])
        XCTAssertFalse(options[5].haveAll)
    }

    func testFoodPastItsDateDoesNotCount() {
        let options = MealSwap.options(recipes: [MealSwap.Source(name: "Salmon", ingredients: ["2 salmon fillets"])],
                                       stock: [MealSwap.Stock(name: "Salmon", status: .expired),
                                               MealSwap.Stock(name: "Leftover curry", status: .expired, isLeftover: true)])
        XCTAssertEqual(options.map(\.title), ["Salmon"])
        XCTAssertEqual(options[0].missing, ["salmon fillets"])
    }

    func testLeftoverNamesAndServings() {
        XCTAssertEqual(Leftovers.name(for: "Turkey chili"), "Leftover Turkey chili")
        XCTAssertEqual(Leftovers.name(for: "Leftover Turkey chili"), "Leftover Turkey chili")
        XCTAssertEqual(Leftovers.dish(from: "Leftover Turkey chili"), "Turkey chili")
        XCTAssertEqual(Leftovers.quantity(1), "1 serving")
        XCTAssertEqual(Leftovers.servings(in: "3 servings"), 3)
        XCTAssertEqual(Leftovers.servings(in: ""), 1)
        XCTAssertEqual(Leftovers.servings(in: "500 g"), 1)
    }
}
