import XCTest
@testable import Daily

/// Everything here happens around Tuesday, January 13, 2026 at 5:15 p.m.
final class OneDayTests: XCTestCase {
    private let cal = Calendar.current

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    private var now: Date { at(13, 17, 15) }

    private let known = OneAdd.Known(
        recipes: [OneAdd.Food(name: "Salmon and rice", calories: 610, protein: 46),
                  OneAdd.Food(name: "Chicken burrito bowl", calories: 520, protein: 40),
                  OneAdd.Food(name: "Turkey chili", calories: 480, protein: 38)],
        logged: [OneAdd.Food(name: "Yogurt bowl", calories: 300, protein: 25),
                 OneAdd.Food(name: "Yogurt bowl", calories: 999, protein: 1)],
        workouts: ["Back", "Chest", "Legs"], nextWorkout: "Chest")

    private func read(_ text: String, at date: Date? = nil) -> [OneAdd.Part] {
        OneAdd.parts(text, known: known, now: date ?? now)
    }

    private func event(_ text: String, at date: Date? = nil) -> OneAdd.Event? {
        guard let part = read(text, at: date).first, case .event(let event) = part.kind else { return nil }
        return event
    }

    // MARK: Splitting and food

    func testFoodAndARun() {
        let parts = read("Chicken bowl and a 20 min run")
        XCTAssertEqual(parts.map(\.title), ["Chicken burrito bowl", "20 min run"])
        XCTAssertEqual(parts.first?.kind, .food(OneAdd.Food(name: "Chicken burrito bowl", calories: 520, protein: 40), slot: nil, at: nil))
        XCTAssertEqual(parts.last?.kind, .cardio(OneAdd.Cardio(kind: .run, minutes: 20), at: nil))
    }

    func testDishesWithAndStayWhole() {
        let titles = read("salmon and rice, mac & cheese and 2 glasses of water").map(\.title)
        XCTAssertEqual(titles, ["Salmon and rice", "Mac and cheese", "16 oz of water"])
    }

    func testDictatedSentences() {
        let parts = read("Yogurt bowl. Twenty minute run. Call mom at 7 p.m.")
        XCTAssertEqual(parts.map(\.title), ["Yogurt bowl", "20 minute run", "Call mom"])
    }

    func testUnknownFoodHasNoNumbers() {
        XCTAssertEqual(read("I had a watermelon").first?.kind, .food(OneAdd.Food(name: "Watermelon"), slot: nil, at: nil))
    }

    func testNewestLoggedNumbersWin() {
        XCTAssertEqual(read("yogurt bowl").first?.kind,
                       .food(OneAdd.Food(name: "Yogurt bowl", calories: 300, protein: 25), slot: nil, at: nil))
    }

    func testSayingWhichMeal() {
        let chili = OneAdd.Food(name: "Turkey chili", calories: 480, protein: 38)
        XCTAssertEqual(read("turkey chili for lunch").first?.kind, .food(chili, slot: .lunch, at: nil))
        XCTAssertEqual(read("Lunch: turkey chili").first?.kind, .food(chili, slot: .lunch, at: nil))
    }

    func testFoodAtATimeThatHasPassedIsLoggedThen() {
        XCTAssertEqual(read("eggs at 8 a.m.").first?.kind, .food(OneAdd.Food(name: "Eggs"), slot: nil, at: at(13, 8)))
        // Tonight's pizza is a plan.
        XCTAssertEqual(event("pizza tonight"), OneAdd.Event(start: at(13, 19), kind: .food))
    }

    func testHalfTypedTextAddsNothingExtra() {
        XCTAssertEqual(read("Chicken bowl and a").count, 1)
        XCTAssertEqual(read("Chicken bowl and").count, 1)
        XCTAssertTrue(read("").isEmpty)
        XCTAssertTrue(read("at 7").isEmpty)
        XCTAssertTrue(read(" , \n").isEmpty)
    }

    // MARK: Training and water

    func testLengths() {
        func minutes(_ text: String) -> Int? {
            guard let part = read(text).first, case .cardio(let cardio, _) = part.kind else { return nil }
            return cardio.minutes
        }
        XCTAssertEqual(minutes("half an hour walk"), 30)
        XCTAssertEqual(minutes("an hour and a half bike ride"), 90)
        XCTAssertEqual(minutes("one hour and 20 minutes run"), 80)
        XCTAssertEqual(minutes("yoga for an hour"), 60)
        XCTAssertEqual(minutes("45-minute swim"), 45)
        XCTAssertNil(minutes("5k run"))
    }

    func testRunningErrandsIsNotCardio() {
        XCTAssertEqual(event("run errands at 6"), OneAdd.Event(start: at(13, 18)))
    }

    func testWorkoutsByName() {
        XCTAssertEqual(read("chest").first?.kind, .workout("Chest"))
        XCTAssertEqual(read("leg day").first?.kind, .workout("Legs"))
        XCTAssertEqual(read("workout").first?.kind, .workout("Chest"))
        XCTAssertEqual(event("chest at 6"), OneAdd.Event(start: at(13, 18), kind: .gym))
    }

    func testRunLaterIsPlanned() {
        XCTAssertEqual(event("run at 7:30 for 45 min"), OneAdd.Event(start: at(13, 19, 30), minutes: 45, kind: .gym))
    }

    func testWater() {
        XCTAssertEqual(read("16 oz water").first?.kind, .water(16))
        XCTAssertEqual(read("a glass of water").first?.kind, .water(8))
        XCTAssertEqual(read("water").first?.kind, .water(8))
        // 500 / 29.5735 = 16.9
        XCTAssertEqual(read("500 ml water").first?.kind, .water(17))
    }

    func testCaloriesForWalksAndYoga() {
        XCTAssertNil(OneAdd.calories(OneAdd.Cardio(kind: .run, minutes: 20), bodyLb: 170))
        XCTAssertEqual(OneAdd.calories(OneAdd.Cardio(kind: .other, minutes: 60, effort: .unknown), bodyLb: 170), 0)
        let walk = OneAdd.calories(OneAdd.Cardio(kind: .inclineWalk, minutes: 30, effort: .flatWalk), bodyLb: 170) ?? 0
        XCTAssertGreaterThan(walk, 0)
        XCTAssertLessThan(Double(walk), Burn.machine(.inclineWalk, minutes: 30, bodyLb: 170))
    }

    // MARK: Times and days

    func testHoursWithoutAmOrPm() {
        XCTAssertEqual(event("call Sam at 7"), OneAdd.Event(start: at(13, 19)))
        XCTAssertEqual(event("call Sam at 7", at: at(13, 6)), OneAdd.Event(start: at(13, 7)))
        // Both sevens have passed.
        XCTAssertEqual(event("call Sam at 7", at: at(13, 21)), OneAdd.Event(start: at(14, 7)))
        XCTAssertEqual(event("dentist at 3", at: at(13, 9)), OneAdd.Event(start: at(13, 15)))
        XCTAssertEqual(event("call Sam at half past 7"), OneAdd.Event(start: at(13, 19, 30)))
    }

    func testATimeThatHasPassedMeansTomorrow() {
        XCTAssertEqual(event("dentist 3pm"), OneAdd.Event(start: at(14, 15)))
        XCTAssertEqual(event("meet Ana at noon"), OneAdd.Event(start: at(14, 12)))
    }

    func testDays() {
        XCTAssertEqual(event("dentist Thursday 3pm"), OneAdd.Event(start: at(15, 15)))
        XCTAssertEqual(event("dentist next Thursday at 9:30"), OneAdd.Event(start: at(22, 9, 30)))
        XCTAssertEqual(event("haircut sat at 11"), OneAdd.Event(start: at(17, 11)))
        XCTAssertEqual(event("concert Jan 23"), OneAdd.Event(start: at(23, 19)))
        XCTAssertEqual(event("coffee tomorrow morning"), OneAdd.Event(start: at(14, 9), kind: .food))
        XCTAssertEqual(event("yoga every Thursday at 7am"),
                       OneAdd.Event(start: at(15, 7), minutes: 30, kind: .gym, repeats: .weekly))
    }

    func testRanges() {
        XCTAssertEqual(event("meeting tomorrow 2-3:30pm"), OneAdd.Event(start: at(14, 14), minutes: 90))
        XCTAssertEqual(event("conference Friday from 9 to 5"), OneAdd.Event(start: at(16, 9), minutes: 480))
        XCTAssertEqual(event("study tomorrow 11-1pm"), OneAdd.Event(start: at(14, 11), minutes: 120))
        XCTAssertEqual(read("2-3 eggs").first?.title, "2-3 eggs")
    }

    func testTwoPeopleOneDinner() {
        let parts = read("Dinner with Sam and Alex at 7")
        XCTAssertEqual(parts.map(\.title), ["Dinner with Sam and Alex"])
        XCTAssertEqual(parts.first?.kind, .event(OneAdd.Event(start: at(13, 19), kind: .food)))
    }

    func testWhichMealItCountsAs() {
        let planned: [MealSlot: String] = [.breakfast: "Yogurt bowl", .dinner: "Salmon and rice"]
        XCTAssertEqual(OneAdd.slot(said: nil, dish: "yogurt bowl", at: now, planned: planned), .breakfast)
        XCTAssertEqual(OneAdd.slot(said: .lunch, dish: "yogurt bowl", at: now, planned: planned), .lunch)
        // 5:15 p.m. is dinner time.
        XCTAssertEqual(OneAdd.slot(said: nil, dish: "Toast", at: now, planned: planned), .dinner)
    }

    // MARK: The day's list

    private func item(_ id: String, _ kind: OneThing.Kind, _ start: Date, _ end: Date, leaveBy: Date? = nil,
                      done: Bool = false) -> OneThing.Item {
        OneThing.Item(id: id, title: id.capitalized, start: start, end: end, leaveBy: leaveBy, kind: kind, symbol: "circle", done: done)
    }

    /// The day in the design: work until 5:15, chest at 5:30, a train at 6:52, dinner, a call, bed.
    private func day() -> [OneThing.Item] {
        [
            item("wake", .quiet, at(13, 7), at(13, 7, 30)),
            item("breakfast", .meal, at(13, 8), at(13, 8, 30), done: true),
            item("work", .work, at(13, 9), at(13, 17, 15)),
            item("lunch", .meal, at(13, 12, 15), at(13, 12, 45), done: true),
            item("gym", .workout, at(13, 17, 30), at(13, 18, 15)),
            item("home", .ride, at(13, 18, 52), at(13, 19, 20), leaveBy: at(13, 18, 40)),
            item("dinner", .meal, at(13, 19, 30), at(13, 20)),
            item("call", .event, at(13, 20, 45), at(13, 21, 15)),
            item("wind", .quiet, at(13, 22, 30), at(13, 23))
        ]
    }

    private func words(_ entries: [OneDayList.Entry]) -> [String] {
        entries.map { entry in
            switch entry {
            case .item(let item): return item.id
            case .gap(let gap): return OneDayList.length(gap.minutes)
            }
        }
    }

    func testTheEvening() {
        let list = OneDayList.split(day(), at: now)
        XCTAssertEqual(list.done.map(\.id), ["breakfast", "work", "lunch"])
        XCTAssertNil(list.now)
        XCTAssertEqual(OneDayList.freeUntil(list, now: now), at(13, 17, 30))
        // 6:15 to 6:40 is too short to mark, and the free time right now is on the card.
        XCTAssertEqual(words(OneDayList.entries(list, now: now)),
                       ["gym", "home", "dinner", "45 min", "call", "1 h 15 min", "wind"])
    }

    func testTheMorning() {
        let morning = at(13, 10, 30)
        var items = day()
        items[3].done = false
        let list = OneDayList.split(items, at: morning)
        XCTAssertEqual(list.done.map(\.id), ["breakfast"])
        XCTAssertEqual(list.now?.id, "work")
        // Lunch is inside work, so nothing is free around it.
        XCTAssertEqual(words(OneDayList.entries(list, now: morning)).prefix(3), ["lunch", "gym", "home"])
    }

    func testAMealYouForgotStaysWithoutFreeTimeAfterIt() {
        var items = day()
        items[1].done = false
        let list = OneDayList.split(items, at: now)
        XCTAssertEqual(words(OneDayList.entries(list, now: now)).prefix(2), ["breakfast", "gym"])
    }

    func testAMeetingOverWorkIsWhatIsOnNow() {
        let time = at(13, 14, 40)
        let list = OneDayList.split(day() + [item("review", .event, at(13, 14, 30), at(13, 15, 15))], at: time)
        XCTAssertEqual(list.now?.id, "review")
        XCTAssertEqual(list.rest.first?.id, "work")
    }

    func testARideIsOnFromWhenYouLeave() {
        XCTAssertEqual(OneDayList.split(day(), at: at(13, 18, 45)).now?.id, "home")
        XCTAssertNil(OneDayList.split(day(), at: at(13, 18, 39)).now)
    }

    func testOpenSpots() {
        // At 5:15 the 15 minutes before chest are too short.
        XCTAssertEqual(words(OneDayList.openSpots(day(), from: now)),
                       ["gym", "home", "dinner", "45 min", "call", "1 h 15 min", "wind"])
        // At 8:03 p.m. the spot starts at 8:15, and there are 30 minutes until the call.
        XCTAssertEqual(words(OneDayList.openSpots(day(), from: at(13, 20, 3))),
                       ["30 min", "call", "1 h 15 min", "wind"])
        // The night before you get up isn't open. Finished meals leave their time free.
        XCTAssertEqual(words(OneDayList.openSpots(day(), from: at(13, 0))).prefix(3), ["wake", "work", "gym"])
    }

    func testSpotNames() {
        XCTAssertEqual(OneDayList.spotName(at(13, 10)), "Morning is open")
        XCTAssertEqual(OneDayList.spotName(at(13, 15, 30)), "Afternoon is open")
        XCTAssertEqual(OneDayList.spotName(at(13, 21, 30)), "Evening is open")
    }

    func testLength() {
        XCTAssertEqual(OneDayList.length(45), "45 min")
        XCTAssertEqual(OneDayList.length(60), "1 h")
        XCTAssertEqual(OneDayList.length(75), "1 h 15 min")
    }

    func testDetails() {
        let meal = item("dinner", .meal, at(13, 19, 30), at(13, 20))
        XCTAssertEqual(OneDayList.detail(meal, protein: 46), "46 g protein")
        XCTAssertEqual(OneDayList.detail(meal, isPlanned: false), "Nothing planned yet")
        let gym = item("gym", .workout, at(13, 17, 30), at(13, 18, 15))
        XCTAssertEqual(OneDayList.detail(gym, lifts: 4), "4 lifts, 45 min")
    }

    func testEndOfANewEvent() {
        XCTAssertEqual(OneDayList.minutes(from: at(15, 9), to: at(15, 9, 45)), 45)
        // Ending before it starts is the next day.
        XCTAssertEqual(OneDayList.minutes(from: at(15, 23), to: at(15, 1)), 120)
    }

    func testCallLinks() {
        let notes = "Agenda: https://example.com/doc and join at https://us02web.zoom.us/j/123"
        XCTAssertEqual(OneDayList.callLink(in: ["", notes])?.host, "us02web.zoom.us")
        XCTAssertNil(OneDayList.callLink(in: ["Room 4B", "https://notzoom.us.example.com/j/1"]))
    }

    // MARK: Focus

    func testAddingTimeToATimer() {
        let settings = Pomodoro.Settings()
        let running = Pomodoro.start(.focus, label: "", round: 1, settings: settings, at: now)
        let longer = OneDayList.longer(running, by: 300)
        XCTAssertEqual(Pomodoro.remaining(longer, at: now), 30 * 60)
        let held = OneDayList.longer(Pomodoro.pause(running, at: at(13, 17, 25)), by: 300)
        // 15 minutes were left, and 10 are done either way.
        XCTAssertEqual(held.pausedRemaining, 20 * 60)
        XCTAssertEqual(Pomodoro.elapsed(held, at: now), 10 * 60)
    }

    func testFocusNote() {
        let settings = Pomodoro.Settings()
        XCTAssertEqual(OneDayList.focusNote(phase: .focus, round: 1, settings: settings, next: nil), "Then a 5 minute break.")
        XCTAssertEqual(OneDayList.focusNote(phase: .focus, round: 4, settings: settings, next: nil), "Then a 15 minute break.")
        XCTAssertEqual(OneDayList.focusNote(phase: .shortBreak, round: 2, settings: settings, next: nil), "Then round 3.")
    }
}
