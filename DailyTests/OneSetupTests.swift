import XCTest
@testable import Daily

/// Work is 9:00–17:00 (540–1020), a workout 75 minutes, and getting to the gym 15, unless a test says otherwise.
final class OneSetupTests: XCTestCase {
    private let defaults = UserDefaults.standard
    private let noTimes: (String) -> [Int] = { _ in [] }

    override func setUp() { clear() }
    override func tearDown() { clear() }

    private func clear() {
        resetPrefs()
        let keys = [OneThing.commuteKey, OneThing.waterKey, OneThing.photoKey, CalendarSync.showKey, OneSetup.gymPerWeekKey,
                    Burn.weightKey, Pref.breakfast, "pref.travelModes", "pref.travelBacks"]
        for key in keys { defaults.removeObject(forKey: key) }
    }

    /// Shuttle all week, the train home after training on Tuesday, and a workout on Saturday.
    private func shuttleWeek() -> OneSetup.Draft {
        var draft = OneSetup.Draft()
        draft.toggle(.shuttle)
        draft.toggleTraining(1)
        draft.toggleTraining(5)
        draft.toggle(.train)
        return draft
    }

    private func answers() -> SetupAnswers { OneSetup.answers(OneSetup.Draft()) }

    // MARK: Taps

    func testFirstWayFillsTheWorkWeek() {
        var draft = OneSetup.Draft()
        draft.toggle(.drive)
        XCTAssertEqual(draft.days.map(\.out), [.drive, .drive, .drive, .drive, .drive, nil, nil])
        XCTAssertEqual(draft.days.map(\.back), [.drive, .drive, .drive, .drive, .drive, nil, nil])
        draft.toggle(.bike)
        XCTAssertEqual(draft.days[0].out, .drive, "A second way changes nothing by itself")
        draft.toggle(.drive)
        XCTAssertEqual(draft.modes, [.bike])
        XCTAssertEqual(draft.days[0], OneSetup.Day(out: .bike, back: .bike), "Days move to the way that's left")
    }

    func testTrainHomeIsSuggestedAfterTraining() {
        let draft = shuttleWeek()
        XCTAssertEqual(draft.modes, [.shuttle, .train])
        XCTAssertEqual(draft.days[0], OneSetup.Day(out: .shuttle, back: .shuttle))
        XCTAssertEqual(draft.days[1], OneSetup.Day(out: .shuttle, back: .train, train: 1050))
        XCTAssertEqual(draft.days[5], OneSetup.Day(train: 1050))
    }

    func testTappingATripGoesRound() {
        var draft = OneSetup.Draft()
        draft.toggle(.shuttle)
        draft.toggle(.train)
        draft.tapOut(0)
        XCTAssertEqual(draft.days[0], OneSetup.Day(out: .train, back: .shuttle))
        draft.tapOut(0)
        XCTAssertEqual(draft.days[0], OneSetup.Day(out: .remote, back: .remote))
        draft.tapOut(0)
        XCTAssertEqual(draft.days[0], OneSetup.Day())
        draft.tapOut(0)
        XCTAssertEqual(draft.days[0], OneSetup.Day(out: .shuttle, back: .shuttle))
        draft.tapBack(0)
        XCTAssertEqual(draft.days[0], OneSetup.Day(out: .shuttle, back: .train))
        draft.tapBack(0)
        XCTAssertEqual(draft.days[0].back, .shuttle)
        draft.tapBack(6)
        XCTAssertEqual(draft.days[6], OneSetup.Day(out: .shuttle, back: .shuttle), "A trip back on a day off starts one there too")
    }

    // MARK: One day

    func testWhereAWorkoutGoes() {
        func place(_ time: Int) -> OneSetup.Place { OneSetup.place(of: time, start: 540, end: 1020, length: 75) }
        XCTAssertEqual(place(7 * 60), .before)
        XCTAssertEqual(place(12 * 60), .during, "Back at your desk by 1:15")
        XCTAssertEqual(place(15 * 60 + 15), .after, "Done at 4:30, so you go home from there")
        XCTAssertEqual(place(17 * 60 + 30), .after)
    }

    func testTrainingAfterWorkMatchesSetup() {
        let draft = shuttleWeek()
        let made = OneSetup.plan(draft)
        let steps = made.routines["gym"] ?? []
        let setup = Setup.plan(OneSetup.answers(draft)).routines["gym"] ?? []
        XCTAssertEqual(steps.map(\.id), ["out", "work", "go", "gym", "home"])
        XCTAssertEqual(steps.map(\.id), setup.map(\.id))
        XCTAssertEqual(setup[1].endTime, 1035, "Setup would have you work until you leave for the gym")
        XCTAssertEqual(steps[1].endTime, 1020, "Work still ends at 5:00")
        XCTAssertEqual(steps[2], setup[2])
        XCTAssertEqual(steps[3], setup[3])
        XCTAssertEqual(steps[4].kind, .caltrain)
        XCTAssertEqual(steps[0].time, 495, "A 35 minute shuttle that gets in ten minutes early")
    }

    func testTrainingOnADayAtHome() {
        // Setup's own version has a workout too, but with trips to and from a gym nobody mentioned.
        var a = SetupAnswers()
        a.modes = [.remote]
        a.gym = true
        a.gymMode = .remote
        a.gymHome = .remote
        XCTAssertEqual(Setup.plan(a).routines["gym"]?.map(\.id), ["work", "go", "gym", "home"])

        let steps = OneSetup.steps(for: OneSetup.Day(out: .remote, back: .remote, train: 1050), answers())
        XCTAssertEqual(steps.map(\.id), ["work", "gym"])
        XCTAssertEqual(steps[0].endTime, 1020)
        XCTAssertEqual(steps[1].time, 1050)
        XCTAssertEqual(steps[1].duration, 75)
        XCTAssertFalse(steps[1].isDeparture)
    }

    func testTrainingBeforeAndDuringWork() {
        let early = OneSetup.steps(for: OneSetup.Day(out: .drive, back: .drive, train: 420), answers())
        XCTAssertEqual(early.map(\.id), ["gym", "out", "work", "home"])
        XCTAssertEqual(early[1].time, 505, "30 minutes of driving and 5 to park")
        XCTAssertEqual(early[2].endTime, 1020)
        let noon = OneSetup.steps(for: OneSetup.Day(out: .drive, back: .drive, train: 720), answers())
        XCTAssertEqual(noon.map(\.id), ["out", "work", "gym", "work-2", "home"], "Work goes on after lunch")
        XCTAssertEqual(noon[1].endTime, 720)
        XCTAssertEqual(noon[3].time, 795)
        XCTAssertEqual(noon[3].endTime, 1020)
        XCTAssertEqual(noon[4].time, 1020)
        let moved = OneSetup.moved(noon, start: 30, end: 60)
        XCTAssertEqual(moved.map(\.time), [535, 570, 720, 795, 1080])
        XCTAssertEqual(moved.map(\.endTime), [nil, 720, nil, 1080, nil])
    }

    func testDaysReadBackTheSame() {
        let days = [
            OneSetup.Day(out: .drive, back: .drive),
            OneSetup.Day(out: .drive, back: .drive, train: 420),
            OneSetup.Day(out: .shuttle, back: .train, train: 1050),
            OneSetup.Day(out: .shuttle, back: .shuttle, train: 1050),
            OneSetup.Day(out: .drive, back: .train, train: 1050),
            OneSetup.Day(out: .drive, back: .bus, train: 1050),
            OneSetup.Day(out: .bike, back: .shuttle, train: 1050),
            OneSetup.Day(out: .train, back: .train, train: 720),
            OneSetup.Day(out: .shuttle, back: .drive),
            OneSetup.Day(out: .bike, back: .bus),
            OneSetup.Day(out: .remote, back: .remote),
            OneSetup.Day(out: .remote, back: .remote, train: 1050),
            OneSetup.Day(train: 1050),
            OneSetup.Day()
        ]
        for day in days {
            XCTAssertEqual(OneSetup.day(from: OneSetup.steps(for: day, answers()), timesFor: noTimes), day)
        }
    }

    // MARK: The week

    func testWeekWithAWeekendWorkout() {
        let plan = OneSetup.plan(shuttleWeek())
        XCTAssertEqual(plan.week, ["shuttle", "gym", "shuttle", "shuttle", "shuttle", "gym-2", "off"])
        XCTAssertEqual(plan.types.map(\.id), ["shuttle", "train", "gym", "gym-2"])
        XCTAssertEqual(plan.routines["gym-2"]?.map(\.kind), [.gym], "No work and no rides on Saturday")
        // Tuesday: done at 6:45, ten minutes to the station and ten more to a train, home at 7:35.
        XCTAssertEqual(plan.dinner, 19 * 60 + 45)
    }

    func testNoCommuteAtAll() {
        var draft = OneSetup.Draft()
        draft.toggle(.shuttle)
        draft.toggleTraining(2)
        draft.commute = false
        let plan = OneSetup.plan(draft)
        XCTAssertEqual(plan.week, ["off", "off", "gym", "off", "off", "off", "off"])
        XCTAssertEqual(plan.types.map(\.id), ["remote", "gym"], "Never empty, or the original shuttle week would come back")
        XCTAssertEqual(plan.routines["gym"]?.map(\.kind), [.gym])
        XCTAssertEqual(plan.dinner, 18 * 60 + 45, "Right after a workout that ends at 6:45")
    }

    func testNothingPickedSavesAQuietWeek() {
        var draft = OneSetup.Draft()
        draft.commute = false
        OneSetup.apply(draft)
        let planner = DayPlanner(pattern: defaults.string(forKey: OneSetup.patternKey) ?? "", overrides: [])
        for index in 0..<7 { XCTAssertNil(planner.type(for: day(index))) }
        XCTAssertEqual(MySchedule.dinner, ClockTime(18, 30))
        XCTAssertTrue(defaults.bool(forKey: Setup.doneKey))
    }

    func testApplyLeavesWhatItDidntAsk() {
        defaults.set(150, forKey: Pref.proteinGoal)
        var draft = shuttleWeek()
        draft.water = true
        OneSetup.apply(draft)
        XCTAssertEqual(defaults.integer(forKey: Pref.proteinGoal), 150)
        XCTAssertNil(defaults.object(forKey: Burn.weightKey), "No made-up body weight")
        XCTAssertNil(defaults.object(forKey: Pref.wake))
        XCTAssertTrue(defaults.bool(forKey: OneThing.waterKey))
        XCTAssertFalse(defaults.bool(forKey: OneThing.photoKey))
        XCTAssertEqual(defaults.integer(forKey: OneSetup.gymPerWeekKey), 2)
        let planner = DayPlanner(pattern: defaults.string(forKey: OneSetup.patternKey) ?? "", overrides: [])
        XCTAssertEqual(planner.type(for: day(1)), .gym)
        let saturday = planner.blocks(for: day(5), lunchNote: nil, dinnerNote: nil)
        XCTAssertEqual(saturday.map(\.id), ["wake", "lunch", "gym", "dinner", "wind"])
    }

    // MARK: Running it again

    func testRunningAgainWithoutChangesKeepsEverything() {
        OneSetup.apply(shuttleWeek())
        var steps = Routines.steps(for: .shuttle)
        steps[0].note = "Corner of 4th"
        Routines.save(steps, for: .shuttle)

        let again = OneSetup.draft()
        XCTAssertEqual(again.days, shuttleWeek().days)
        XCTAssertEqual(again.modes, [.shuttle, .train])
        XCTAssertEqual(again.workStart, 540)
        XCTAssertEqual(again.workEnd, 1020)
        let plan = OneSetup.plan(again)
        XCTAssertEqual(plan.week, ["shuttle", "gym", "shuttle", "shuttle", "shuttle", "gym-2", "off"])
        XCTAssertEqual(plan.routines["shuttle"]?.first?.note, "Corner of 4th")
        XCTAssertNil(plan.dinner, "Your dinner time is yours now")
        XCTAssertEqual(plan.types.map(\.id), ["shuttle", "train", "gym", "gym-2"])
    }

    func testRunningAgainReusesDaysYouHave() {
        OneSetup.apply(shuttleWeek())
        var draft = OneSetup.draft()
        draft.toggleTraining(3)
        XCTAssertEqual(OneSetup.plan(draft).week[3], "gym", "Same as Tuesday")
        draft.toggleTraining(1)
        XCTAssertEqual(OneSetup.plan(draft).week[1], "shuttle")
        draft.toggleTraining(1)
        XCTAssertEqual(draft.days[1], shuttleWeek().days[1], "Off and on again is no change")

        draft.setTrainTime(18 * 60)
        let later = OneSetup.plan(draft)
        XCTAssertEqual(later.week, ["shuttle", "gym", "shuttle", "gym", "shuttle", "gym-2", "off"])
        XCTAssertEqual(later.types.count, 4, "The old workout days are replaced, not piled up")
        XCTAssertEqual(later.routines["gym"]?.first { $0.id == "go" }?.time, 18 * 60 - 15)
    }

    /// From the original kinds of day, where the workout has an end instead of a length.
    func testMovingTrainingKeepsYourTrains() {
        defaults.set(true, forKey: Setup.doneKey)
        var draft = OneSetup.draft()
        XCTAssertEqual(draft.trainTime, 15 * 60 + 30)
        draft.setTrainTime(17 * 60)
        let plan = OneSetup.plan(draft)
        XCTAssertEqual(plan.week, ["shuttle", "gym", "gym", "shuttle", "caltrain", "off", "off"])
        let steps = plan.routines["gym"] ?? []
        XCTAssertEqual(steps.map(\.id), ["out", "work", "go", "gym", "home"])
        XCTAssertEqual(steps.first { $0.id == "go" }?.time, 16 * 60 + 30, "Still half an hour to get there")
        XCTAssertEqual(steps.first { $0.id == "gym" }?.duration, 85)
        XCTAssertEqual(steps.last?.timetableID, Timetable.fromSunnyvale)
    }

    func testFinishingAgainLeavesYourOwnDaysAlone() {
        OneSetup.apply(shuttleWeek())
        let before = defaults.string(forKey: OneSetup.patternKey)
        var steps = Array(Routines.steps(for: .shuttle).prefix(2))
        steps.append(RoutineStep(id: "bus", title: "Bus to the climbing gym", kind: .bus, time: 1020, duration: 20))
        steps.append(RoutineStep(id: "climb", title: "Climbing", kind: .hangout, timing: .afterPrevious, duration: 90))
        steps.append(RoutineStep(id: "home", title: "Ride home", kind: .drive, timing: .afterPrevious, duration: 25))
        Routines.save(steps, for: .shuttle)
        OneSetup.apply(OneSetup.draft())
        XCTAssertEqual(defaults.string(forKey: OneSetup.patternKey), before)
        XCTAssertEqual(Routines.steps(for: .shuttle), steps)
    }

    func testNoCommuteThenTrainingReadsBackInTheWeek() {
        var draft = OneSetup.Draft()
        draft.toggleTraining(1)
        draft.commute = false
        OneSetup.apply(draft)
        XCTAssertEqual(DayMix.training(on: 1), ClockTime(17, 30))
        XCTAssertNil(DayMix.training(on: 0))
        XCTAssertNil(DayMix.travel(on: 1))
        XCTAssertFalse(defaults.bool(forKey: OneThing.commuteKey))
        let planner = DayPlanner(pattern: defaults.string(forKey: OneSetup.patternKey) ?? "", overrides: [])
        XCTAssertEqual(planner.blocks(for: day(1), lunchNote: nil, dinnerNote: nil).map(\.id), ["wake", "lunch", "gym", "dinner", "wind"])
    }

    func testSwitchingCommuteOffLaterKeepsWork() {
        var first = OneSetup.Draft()
        first.toggle(.drive)
        OneSetup.apply(first)
        var draft = OneSetup.draft()
        XCTAssertTrue(draft.commute)
        draft.commute = false
        XCTAssertEqual(draft.finalDays[0], OneSetup.Day(out: .remote, back: .remote))
        XCTAssertNil(draft.finalDays[5].out)

        // Hidden from Today before setup opened: your rides aren't touched.
        defaults.set(false, forKey: OneThing.commuteKey)
        let hidden = OneSetup.draft()
        XCTAssertFalse(hidden.commute)
        XCTAssertEqual(hidden.finalDays[0], OneSetup.Day(out: .drive, back: .drive))
    }

    func testMovingWorkHours() {
        let steps = OneSetup.steps(for: OneSetup.Day(out: .drive, back: .drive), answers())
        let moved = OneSetup.moved(steps, start: 30, end: 60)
        XCTAssertEqual(moved.map(\.time), [535, 570, 1080])
        XCTAssertEqual(moved[1].endTime, 1080)
        let shuttle = OneSetup.steps(for: OneSetup.Day(out: .shuttle, back: .shuttle), answers())
        XCTAssertEqual(OneSetup.moved(shuttle, start: 30, end: 60)[0].time, shuttle[0].time, "The shuttle runs when it runs")
    }

    func testMoveWorkReachesSavedRoutines() {
        var draft = OneSetup.Draft()
        draft.toggle(.drive)
        OneSetup.apply(draft)
        OneSetup.moveWork(from: 540, to: 600)
        let pattern = defaults.string(forKey: OneSetup.patternKey) ?? ""
        XCTAssertEqual(OneSetup.read(pattern: pattern).workStart, 600)
        XCTAssertEqual(OneSetup.read(pattern: pattern).workEnd, 1020)
        XCTAssertEqual(OneSetup.read(pattern: pattern).routines["drive"]?.first?.time, 565)
        XCTAssertEqual(MySchedule.workStart, ClockTime(10, 0))
    }

    // MARK: The finished day

    func testPreview() {
        let plan = OneSetup.plan(shuttleWeek())
        XCTAssertEqual(OneSetup.previewDay(plan.days), 1)
        let lines = OneSetup.preview(plan.routines["gym"] ?? [], breakfast: 480, lunch: 720, dinner: 1185, timesFor: noTimes)
        XCTAssertEqual(lines.map(\.id), ["breakfast", "out", "lunch", "workout", "home", "dinner"])
        XCTAssertEqual(lines.map(\.time), [480, 495, 720, 1050, 1145, 1185])
        XCTAssertEqual(lines[1].detail, "At work by " + ClockTime(9, 0).label)
        XCTAssertEqual(lines[3].detail, "75 minutes")
        XCTAssertEqual(lines[4].detail, "Home by " + ClockTime(19, 35).label)
        XCTAssertEqual(lines[5].detail, "After your workout")

        let home = OneSetup.preview(OneSetup.steps(for: OneSetup.Day(out: .remote, back: .remote), answers()),
                                    breakfast: 480, lunch: 720, dinner: 1110, timesFor: noTimes)
        XCTAssertEqual(home.map(\.id), ["breakfast", "work", "lunch", "dinner"])
        XCTAssertEqual(home[3].detail, "")
    }

    func testPreviewDayAndDate() {
        var days = Array(repeating: OneSetup.Day(), count: 7)
        XCTAssertEqual(OneSetup.previewDay(days), 1)
        days[2].train = 1050
        XCTAssertEqual(OneSetup.previewDay(days), 2)
        XCTAssertEqual(OneSetup.nextDate(on: 1, from: day(0, hour: 9)), day(1))
        XCTAssertEqual(OneSetup.nextDate(on: 1, from: day(1, hour: 9)), day(1), "Today counts")
        XCTAssertEqual(OneSetup.nextDate(on: 1, from: day(3)), day(8))
    }

    // MARK: Words

    func testWords() {
        XCTAssertEqual(OneSetup.caption(workouts: 3, dinnerFits: true), "3 workouts a week, with dinner after each")
        XCTAssertEqual(OneSetup.caption(workouts: 1, dinnerFits: false), "1 workout a week")
        XCTAssertEqual(OneSetup.line(in: "Caltrain to Sunnyvale", fallback: "Train"), "Caltrain")
        XCTAssertEqual(OneSetup.line(in: "BART home", fallback: "Train"), "BART")
        XCTAssertEqual(OneSettingsWords.today(["What’s on now", "Commute"]), "What’s on now, commute")
        XCTAssertEqual(OneSettingsWords.today([]), "Food and training only")
        XCTAssertEqual(OneSettingsWords.training([1, 3, 5]), "Tue, Thu and Sat")
        XCTAssertEqual(OneSettingsWords.training([]), "None yet")
        XCTAssertEqual(OneSettingsWords.commute(shuttleWeek().days), "Shuttle and train")
        XCTAssertEqual(OneSettingsWords.commute([OneSetup.Day()]), "No commute")
        XCTAssertEqual(OneSettingsWords.commute([OneSetup.Day(out: .remote, back: .remote)]), "You work at home")
        XCTAssertEqual(OneSettingsWords.step(300, by: 5, in: 40...300), 300)
        XCTAssertEqual(OneSettingsWords.step(140, by: -5, in: 40...300), 135)
    }
}
