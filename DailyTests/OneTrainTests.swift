import XCTest
@testable import Daily

final class OneTrainTests: XCTestCase {
    /// Noon UTC on January 15, 2027, so the day is the same in every US and European time zone.
    private let now = Date(timeIntervalSince1970: 1_800_014_400)

    private func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    private func set(_ exercise: String, _ days: Double, _ weight: Double, _ reps: Int) -> LiftSet {
        LiftSet(exercise: exercise, session: daysAgo(days), weight: weight, reps: reps)
    }

    // MARK: Words

    func testNamesInsideASentence() {
        XCTAssertEqual(OneTrain.inSentence("Bench press"), "bench press")
        XCTAssertEqual(OneTrain.inSentence("DB row"), "DB row")
        XCTAssertEqual(OneTrain.inSentence(""), "")
    }

    func testReasonReadsAsWords() {
        XCTAssertEqual(OneTrain.why(Coach.Target(weight: 160, reps: 8, reason: "+5 lb, you hit all 10s")), "Up 5 lb, you hit all 10s")
        XCTAssertEqual(OneTrain.why(Coach.Target(weight: 55, reps: 9, reason: "Same weight, aim for 9s")), "Same weight, aim for 9s")
    }

    func testSetsOnOneLine() {
        XCTAssertEqual(OneTrain.setsLine([set("Bench press", 0, 160, 8), set("Bench press", 0, 160, 7)]), "160 × 8, 7")
        XCTAssertEqual(OneTrain.setsLine([set("Bench press", 0, 155, 8), set("Bench press", 0, 160, 7)]), "155 × 8, 160 × 7")
        XCTAssertEqual(OneTrain.setsLine([set("Push-up", 0, 0, 12), set("Push-up", 0, 0, 10)]), "12, 10 reps")
        XCTAssertEqual(OneTrain.setsLine([set("Plank", 0, 0, 30)]), "30 sec")
        XCTAssertEqual(OneTrain.setsLine([]), "")
    }

    func testLengths() {
        XCTAssertEqual(OneTrain.length(minutes: 0), "Under a minute")
        XCTAssertEqual(OneTrain.length(minutes: 1), "1 minute")
        XCTAssertEqual(OneTrain.length(minutes: 44), "44 minutes")
        XCTAssertEqual(OneTrain.length(minutes: 60), "1 hour")
        XCTAssertEqual(OneTrain.length(minutes: 132), "2 hours 12 min")
        XCTAssertEqual(OneTrain.restLength(45), "45 sec")
        XCTAssertEqual(OneTrain.restLength(90), "1 min 30 sec")
        XCTAssertEqual(OneTrain.restLength(120), "2 min")
    }

    // MARK: Before

    private func plan(_ weight: Double, _ reps: Int) -> [(weight: Double, reps: Int)] {
        Array(repeating: (weight: weight, reps: reps), count: 3)
    }

    func testFirstLiftSentence() {
        XCTAssertEqual(OneTrain.firstLift("Bench press", plan: plan(160, 8), isNew: false, kind: .barbell),
                       "Warm up with the empty bar, then bench press at 160 lb for 8 reps, 3 times.")
        XCTAssertEqual(OneTrain.firstLift("Bench press", plan: plan(65, 8), isNew: false, kind: .barbell),
                       "Start with bench press at 65 lb for 8 reps, 3 times.")
        XCTAssertEqual(OneTrain.firstLift("Bench press", plan: plan(45, 10), isNew: true, kind: .barbell),
                       "Start with bench press and just the bar, 10 reps, 3 times.")
        XCTAssertEqual(OneTrain.firstLift("Incline dumbbell press", plan: plan(55, 9), isNew: false, kind: .dumbbell),
                       "Start with incline dumbbell press at 55 lb each for 9 reps, 3 times.")
        XCTAssertEqual(OneTrain.firstLift("Lat pulldown", plan: plan(0, 10), isNew: true, kind: .machine),
                       "Start with lat pulldown. Pick a weight you can do 10 times.")
        XCTAssertEqual(OneTrain.firstLift("Push-up", plan: plan(0, 10), isNew: true, kind: .bodyweight),
                       "Start with push-up, 10 reps, 3 times.")
        XCTAssertEqual(OneTrain.firstLift("Plank", plan: plan(0, 30), isNew: true, kind: .bodyweight),
                       "Start with plank, 30 seconds, 3 times.")
    }

    func testNextTrainingDaySkipsToday() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let third = cal.date(byAdding: .day, value: 3, to: today)
        XCTAssertEqual(OneTrain.nextDay(after: now) { $0 == today || $0 == third }, third)
        XCTAssertNil(OneTrain.nextDay(after: now) { $0 == today })
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? now
        XCTAssertEqual(OneTrain.dayName(tomorrow, now: now), "tomorrow")
    }

    func testNextMealIsTheLatestDueThenTheNextOne() {
        func meal(_ id: String, _ minutes: Double, done: Bool = false) -> OneThing.Item {
            let start = now.addingTimeInterval(minutes * 60)
            return OneThing.Item(id: id, title: id, start: start, end: start.addingTimeInterval(1800), kind: .meal,
                                 symbol: "fork.knife", done: done)
        }
        // Lunch was an hour ago and never logged, the snack is due in ten minutes.
        XCTAssertEqual(OneTrain.nextMeal(at: now, items: [meal("lunch", -60), meal("snack", 10), meal("dinner", 90)])?.id, "snack")
        XCTAssertEqual(OneTrain.nextMeal(at: now, items: [meal("lunch", -60, done: true), meal("dinner", 90)])?.id, "dinner")
        // Three hours on, lunch stops asking.
        XCTAssertNil(OneTrain.nextMeal(at: now, items: [meal("lunch", -181)]))
    }

    // MARK: Progress

    func testRiseLooksBackSixMonths() {
        let sets = [set("Bench press", 200, 95, 8), set("Bench press", 60, 140, 8), set("Bench press", 5, 160, 8)]
        let rise = OneTrain.rise("Bench press", in: sets, now: now)
        XCTAssertEqual(rise?.change, 20)
        XCTAssertEqual(rise?.unit, "lb")
        XCTAssertEqual(rise?.points.count, 2)
        XCTAssertNil(OneTrain.rise("Bench press", in: [set("Bench press", 5, 160, 8)], now: now))
    }

    func testBodyweightCountsReps() {
        let rise = OneTrain.rise("Push-up", in: [set("Push-up", 60, 0, 10), set("Push-up", 5, 0, 14)], now: now)
        XCTAssertEqual(rise?.change, 4)
        XCTAssertEqual(rise?.unit, "reps")
        XCTAssertEqual(OneTrain.size(1, unit: "reps"), "1 rep")
        XCTAssertEqual(OneTrain.size(-2.5, unit: "lb"), "2.5 lb")
    }

    func testBestRiseNeedsThreeWorkouts() {
        let squat = [set("Squat", 40, 100, 8), set("Squat", 5, 200, 8)]
        let bench = [set("Bench press", 60, 140, 8), set("Bench press", 30, 150, 8), set("Bench press", 5, 160, 8)]
        XCTAssertEqual(OneTrain.bestRise(in: squat + bench, now: now)?.exercise, "Bench press")
        XCTAssertNil(OneTrain.bestRise(in: squat, now: now))
    }

    func testHeadlines() throws {
        let up = try XCTUnwrap(OneTrain.rise("Squat", in: [set("Squat", 60, 140, 8), set("Squat", 5, 160, 8)], now: now))
        XCTAssertTrue(OneTrain.headline(up, now: now).hasPrefix("Up 20 lb since "))
        XCTAssertTrue(OneTrain.title(up, now: now).hasPrefix("Squat is up 20 lb since "))
        let flat = try XCTUnwrap(OneTrain.rise("Squat", in: [set("Squat", 60, 155, 8), set("Squat", 5, 155, 9)], now: now))
        XCTAssertEqual(OneTrain.headline(flat, now: now), "Steady at 155 lb")
    }

    // MARK: After

    func testGainsCompareWithTheLastTime() {
        let earlier = [set("Bench press", 14, 165, 5), set("Bench press", 7, 155, 10), set("Squat", 7, 200, 8)]
        let done = [set("Bench press", 0, 160, 8), set("Squat", 0, 200, 8), set("Cable fly", 0, 40, 8)]
        XCTAssertEqual(OneTrain.gains(done: done, earlier: earlier), [OneTrain.Gain(exercise: "Bench press", pounds: 5)])
    }

    func testEveryRep() {
        let target = ["Bench press": Coach.Target(weight: 160, reps: 8, reason: "")]
        let full = [set("Bench press", 0, 160, 8), set("Bench press", 0, 160, 9)]
        XCTAssertTrue(OneTrain.hitEveryRep(done: full, targets: target, unfinished: 0))
        XCTAssertFalse(OneTrain.hitEveryRep(done: full, targets: target, unfinished: 1))
        XCTAssertFalse(OneTrain.hitEveryRep(done: [set("Bench press", 0, 160, 7)], targets: target, unfinished: 0))
        XCTAssertFalse(OneTrain.hitEveryRep(done: full, targets: [:], unfinished: 0))
    }

    func testDoneLine() {
        let bench = OneTrain.Gain(exercise: "Bench press", pounds: 5), fly = OneTrain.Gain(exercise: "Cable fly", pounds: 2.5)
        XCTAssertEqual(OneTrain.doneLine(setCount: 12, gains: [bench], hitEveryRep: true, cardio: nil),
                       "12 sets. Bench press went up 5 lb, and you hit every rep.")
        XCTAssertEqual(OneTrain.doneLine(setCount: 12, gains: [bench, fly], hitEveryRep: false, cardio: nil),
                       "12 sets. Bench press went up 5 lb and cable fly 2.5 lb.")
        XCTAssertEqual(OneTrain.doneLine(setCount: 0, gains: [], hitEveryRep: false,
                                         cardio: OneTrain.cardio(minutes: 20, kindRaw: "inclineWalk")), "20 min incline walk.")
        XCTAssertEqual(OneTrain.doneLine(setCount: 0, gains: [], hitEveryRep: false, cardio: nil), "No sets logged this time.")
    }

    func testTheWedgeIsTraining() {
        func at(_ hour: Double) -> Date { now.addingTimeInterval((hour - 12) * 3600) }
        // Work at 8:30, lunch at noon, dinner at 7.
        XCTAssertEqual(OneTrain.slice(start: at(17), end: at(18), workStart: at(8.5), lunch: at(12), dinner: at(19)), 4)
        XCTAssertEqual(OneTrain.slice(start: at(7), end: at(8), workStart: at(8.5), lunch: at(12), dinner: at(19)), 0)
    }

    func testShareText() {
        let text = OneTrain.shareText(name: "Chest", minutes: 44, lifts: [(name: "Bench press", sets: "160 × 8, 8, 8")], cardio: nil)
        XCTAssertEqual(text, "Chest, 44 minutes\nBench press: 160 × 8, 8, 8")
    }
}
