import XCTest
@testable import Daily

final class OneWeeksTests: XCTestCase {
    private let cal = Calendar.current

    /// January 2027 starts on a Friday.
    private func date(_ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0, year: Int = 2027) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func item(_ id: String, _ kind: OneThing.Kind, _ start: Date, minutes: Double = 30, symbol: String = "circle",
                      leaveBy: Date? = nil, detail: String = "") -> OneThing.Item {
        OneThing.Item(id: id, title: id.capitalized, detail: detail, start: start,
                      end: start.addingTimeInterval(minutes * 60), leaveBy: leaveBy, kind: kind, symbol: symbol)
    }

    private func meal(_ day: Date, _ slot: MealSlot, _ name: String, _ source: MealSource = .cooked,
                      protein: Int? = nil) -> FoodEntry {
        FoodEntry(date: day, slot: slot, name: name, source: source, protein: protein)
    }

    // MARK: Week

    func testWeekTitles() {
        XCTAssertEqual([0, 1, -1, 2, -3].map { OneWeeks.title(offset: $0) },
                       ["This week", "Next week", "Last week", "In 2 weeks", "3 weeks ago"])
    }

    func testRangeNamesTheSecondMonthOnlyWhenItChanges() {
        let short = Date.FormatStyle.dateTime.month(.abbreviated).day()
        XCTAssertEqual(OneWeeks.range([date(1, 11), date(1, 17)]),
                       date(1, 11).formatted(short) + " to " + date(1, 17).formatted(.dateTime.day()))
        XCTAssertEqual(OneWeeks.range([date(1, 25), date(2, 1)]),
                       date(1, 25).formatted(short) + " to " + date(2, 1).formatted(short))
        XCTAssertEqual(OneWeeks.range([]), "")
    }

    func testWhatYouHadWinsOverThePlan() {
        let plan = MealPlan(dayKey: "2027-01-12", slot: .dinner, title: "Turkey chili")
        XCTAssertEqual(OneWeeks.dinner(had: nil, plan: nil), .open)
        XCTAssertEqual(OneWeeks.dinner(had: nil, plan: plan), .home("Turkey chili"))
        XCTAssertEqual(OneWeeks.dinner(had: meal(date(1, 12), .dinner, "Tacos"), plan: plan), .home("Tacos"))
        XCTAssertEqual(OneWeeks.dinner(had: meal(date(1, 12), .dinner, "Ramen", .out), plan: plan), .out("Ramen"))
        plan.title = MealPlan.eatOut
        XCTAssertEqual(OneWeeks.dinner(had: nil, plan: plan), .out("Eating out"))
        XCTAssertNil(OneWeeks.Dinner.out("Ramen").dish)
    }

    func testTravelShowsOneRideEachWay() {
        let day = date(1, 12)
        func at(_ hour: Int) -> Date { day.addingTimeInterval(Double(hour) * 3600) }
        let work = item("work", .work, at(9), minutes: 420)
        let walk = item("go", .ride, at(16), symbol: "figure.walk")
        let train = item("home", .ride, at(18), symbol: "tram.fill")
        let shuttle = item("out", .ride, at(8), symbol: "bus.fill")
        XCTAssertEqual(OneWeeks.travel([shuttle, work, walk, train]), ["bus.fill", "tram.fill"])
        XCTAssertEqual(OneWeeks.travel([shuttle, work, walk]), ["bus.fill", "figure.walk"], "A walk counts when it's all there is")
        XCTAssertEqual(OneWeeks.travel([work]), [OneWeeks.houseSymbol])
        XCTAssertEqual(OneWeeks.travel([]), [])
        XCTAssertEqual(OneWeeks.travel([train]), ["tram.fill"])
    }

    func testWeekLineCounts() {
        func row(_ day: Int, _ workout: String?, _ dinner: OneWeeks.Dinner, past: Bool = false) -> OneWeeks.Row {
            OneWeeks.Row(date: date(1, day), isToday: false, isPast: past, workout: workout, travel: [], dinner: dinner)
        }
        XCTAssertEqual(OneWeeks.line([row(11, nil, .home("Chili")), row(12, "Chest", .home("Salmon")), row(13, "Legs", .out("Ramen"))]),
                       "2 workouts, 2 dinners at home")
        XCTAssertEqual(OneWeeks.line([row(11, "Back", .open)]), "1 workout")
        XCTAssertEqual(OneWeeks.line([row(11, nil, .open)]), "Nothing planned yet")
        XCTAssertEqual(OneWeeks.line([row(11, nil, .open, past: true)]), "Nothing saved that week")
    }

    // MARK: A day

    func testDetailLines() {
        let dinner = item("dinner", .meal, date(1, 14, hour: 19, minute: 30))
        func line(_ item: OneThing.Item, planned: Bool = true, protein: Int? = nil, lifts: Int = 0,
                  workoutEnd: Date? = nil, hasEnd: Bool = true) -> String {
            OneWeeks.detail(for: item, planned: planned, protein: protein, lifts: lifts, workoutEnd: workoutEnd, hasEnd: hasEnd)
        }
        XCTAssertEqual(line(dinner, planned: false), "Nothing planned yet")
        XCTAssertEqual(line(dinner, protein: 41), "41 g protein")
        XCTAssertEqual(line(dinner, protein: 41, workoutEnd: date(1, 14, hour: 18, minute: 20)), "41 g, after your workout")
        XCTAssertEqual(line(dinner, protein: 41, workoutEnd: date(1, 14, hour: 8)), "41 g protein", "A morning workout is long over")
        XCTAssertEqual(line(dinner), "Dinner")
        XCTAssertEqual(line(item("gym", .workout, date(1, 14, hour: 17), minutes: 50), lifts: 4), "4 lifts, 50 min")
        XCTAssertEqual(line(item("gym", .workout, date(1, 14, hour: 17), minutes: 50)), "50 min")
        let ride = item("out", .ride, date(1, 14, hour: 8, minute: 45), leaveBy: date(1, 14, hour: 8, minute: 30))
        XCTAssertEqual(line(ride), "Leave by " + OneWeeks.time(date(1, 14, hour: 8, minute: 30)))
        XCTAssertEqual(line(item("call", .event, date(1, 14, hour: 10))), "Until " + OneWeeks.time(date(1, 14, hour: 10, minute: 30)))
        XCTAssertEqual(line(item("call", .event, date(1, 14, hour: 10)), hasEnd: false), "")
        XCTAssertEqual(line(item("call", .event, date(1, 14, hour: 10), detail: "Castro St")), "Castro St")
    }

    func testFactsLeaveOutWhatIsntThere() {
        let back = OneWorkout(date: date(1, 9), name: "Back", sets: 12, minutes: 48)
        let facts = OneWeeks.facts(workouts: [back], protein: 142, calories: 900, dinner: .home("Meatball pasta"),
                                   dinnerLogged: true, steps: 850)
        XCTAssertEqual(facts.map(\.title), ["Back", "142 g of protein", "Meatball pasta", "850 steps"])
        XCTAssertEqual(facts.map(\.detail), ["12 sets, 48 minutes", "900 calories", "Dinner, cooked at home", nil])
        XCTAssertEqual(OneWeeks.facts(workouts: [], protein: 0, calories: 0, dinner: .open, dinnerLogged: false, steps: nil), [])
        XCTAssertNil(OneWorkout(date: date(1, 9), name: "Back", sets: 0, minutes: 0).line)
    }

    func testYourOwnPhotoComesBeforeAMealPhoto() {
        let lunch = meal(date(1, 9, hour: 12), .lunch, "Bowl")
        lunch.photo = Data([1])
        let note = JournalEntry(date: date(1, 9, hour: 20), photo: nil, caption: "Good day")
        let shot = JournalEntry(date: date(1, 9, hour: 9), photo: Data([2]))
        let own = OneMoment.of(entries: [shot, note], meals: [lunch])
        XCTAssertEqual(own.photo, Data([2]))
        XCTAssertEqual(own.caption, "Good day", "The words can come from another check-in")
        XCTAssertEqual(OneMoment.of(entries: [note], meals: [lunch]).photo, Data([1]))
        XCTAssertNil(OneMoment.of(entries: [], meals: []).photo)
    }

    // MARK: Month

    private func january(now: Date) -> OneMonth {
        let food = [
            meal(date(1, 9, hour: 12), .lunch, "Bowl", protein: 60),
            meal(date(1, 9, hour: 19), .dinner, "Meatball pasta", protein: 82),
            meal(date(1, 10, hour: 19), .dinner, "Ramen", .out, protein: 30),
            meal(date(2, 1, hour: 12), .lunch, "Not this month", protein: 500)
        ]
        return OneMonth.build(month: date(1, 20), now: now,
                              workouts: [OneWorkout(date: date(1, 9, hour: 10), name: "Back", sets: 12, minutes: 48)],
                              food: food, journal: [JournalEntry(date: date(1, 9, hour: 20), photo: nil, caption: "Best one yet.")],
                              plans: [MealPlan(dayKey: DayKey.of(date(1, 14)), slot: .dinner, title: "Tacos")],
                              training: [date(1, 9), date(1, 14)], proteinGoal: 140)
    }

    func testMonthGrid() {
        let month = january(now: date(1, 12, hour: 15))
        XCTAssertEqual(month.blanks, 4, "Friday the 1st, with weeks starting on Monday")
        XCTAssertEqual(month.days.count, 31)
        XCTAssertEqual(month.days.map(\.number), Array(1...31))
        XCTAssertEqual([month.days[10].when, month.days[11].when, month.days[12].when], [.past, .today, .ahead])
        XCTAssertEqual(month.firstSelection, date(1, 12))

        let ninth = month.days[8]
        XCTAssertTrue(ninth.trained)
        XCTAssertFalse(ninth.training, "Past days only show what you did")
        XCTAssertTrue(ninth.hitProtein)
        XCTAssertEqual(ninth.dinner, .home("Meatball pasta"))
        XCTAssertEqual(ninth.summary, "Trained, 12 sets. 142 g protein.")
        XCTAssertEqual(ninth.caption, "Best one yet.")

        XCTAssertFalse(month.days[9].hitProtein)
        XCTAssertNil(month.days[9].dinner.dish)
        XCTAssertEqual(month.days[13].summary, "Workout planned. Dinner: Tacos.")
        XCTAssertEqual(month.days[0].summary, "Nothing saved.")
        XCTAssertEqual(month.days[30].summary, "Nothing planned yet.")
    }

    func testAMonthThatsOverOpensOnTheLastDayWithSomething() {
        // The dinner planned for the 14th is the last thing saved.
        XCTAssertEqual(january(now: date(3, 2)).firstSelection, date(1, 14))
        XCTAssertEqual(january(now: date(12, 2, year: 2026)).firstSelection, date(1, 1))
    }

    func testRecapIsForAMonthThatsOver() {
        let now = date(1, 12, hour: 15)
        XCTAssertEqual(OneMonth.recapMonth(viewing: date(1, 5), now: now), date(12, 1, year: 2026))
        XCTAssertEqual(OneMonth.recapMonth(viewing: date(3, 5), now: now), date(12, 1, year: 2026))
        XCTAssertEqual(OneMonth.recapMonth(viewing: date(10, 9, year: 2026), now: now), date(10, 1, year: 2026))
    }

    // MARK: Recap

    func testRecapNumbers() {
        let food = [
            meal(date(1, 5, hour: 12), .lunch, "Turkey chili", protein: 40),
            meal(date(1, 5, hour: 19), .dinner, "turkey chili", protein: 60),
            meal(date(1, 5, hour: 20), .dinner, "Salad"),
            meal(date(1, 6, hour: 12), .lunch, "Leftover Turkey chili", protein: 51),
            meal(date(1, 7, hour: 19), .dinner, "Tacos"),
            meal(date(1, 8, hour: 19), .dinner, "Tacos", .out),
            meal(date(12, 30, hour: 19, year: 2026), .dinner, "Tacos", protein: 900)
        ]
        let workouts = [date(12, 20, year: 2026), date(1, 5), date(1, 7), date(1, 31, hour: 20), date(2, 1)]
        let recap = OneRecap.make(month: date(1, 15), now: date(2, 3), workouts: workouts, food: food, sets: [])
        XCTAssertEqual(recap.trained, 3)
        XCTAssertEqual(recap.trainedBefore, 1)
        XCTAssertEqual(recap.comparison(), "Two more than " + date(12, 1, year: 2026).formatted(.dateTime.month(.wide)) + ".")
        XCTAssertEqual(recap.protein, 76, "100 g one day and 51 g the next")
        XCTAssertEqual(recap.homeDinners, 2, "Two dinners logged on one day count once, and one was out")
        XCTAssertEqual(recap.dishes, [OneRecap.Dish(name: "Turkey chili", times: 3), OneRecap.Dish(name: "Tacos", times: 2)])
        XCTAssertNil(recap.lift)
        XCTAssertEqual(recap.lines, ["Trained 3 times", "76 g of protein a day", "2 dinners at home", "Ate the most: Turkey chili, Tacos"])
    }

    func testRecapOfNothingIsEmpty() {
        let recap = OneRecap.make(month: date(1, 15), now: date(1, 20), workouts: [], food: [], sets: [])
        XCTAssertTrue(recap.isEmpty)
        XCTAssertTrue(recap.isCurrent)
        XCTAssertEqual(recap.comparison(), "So far this month.")
    }

    func testTopLiftComparesWithTheLastWorkoutBefore() {
        func set(_ name: String, _ day: Date, _ weight: Double) -> LiftSet {
            LiftSet(exercise: name, session: day, weight: weight, reps: 8)
        }
        let sets = [
            set("Bench press", date(12, 5, year: 2026), 135), set("Bench press", date(12, 20, year: 2026), 140),
            set("Bench press", date(1, 5), 150), set("Bench press", date(1, 20), 155),
            set("Squat", date(1, 6), 200), set("Squat", date(1, 25), 205),
            set("Pull-up", date(1, 6), 0), set("Pull-up", date(1, 25), 25),
            set("Deadlift", date(2, 2), 300)
        ]
        let lift = OneRecap.topLift(sets, from: date(1, 1), to: date(2, 1))
        XCTAssertEqual(lift, OneRecap.Lift(exercise: "Bench press", gain: 15))
        XCTAssertNil(OneRecap.topLift(sets, from: date(3, 1), to: date(4, 1)))
    }

    func testSleepText() {
        XCTAssertEqual(OneRecap.sleepText(7 * 3600 + 5 * 60), "7 h 5 min")
    }
}
