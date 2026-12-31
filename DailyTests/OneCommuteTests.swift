import XCTest
@testable import Daily

/// Three kinds of day: shuttle both ways, shuttle then gym then Caltrain, and Caltrain both ways.
private enum Sample {
    static let shuttleOut = RoutineStep(id: "out", title: "Shuttle to work", kind: .shuttle, time: 465, duration: 30, walkMinutes: 10)

    static let shuttle: [RoutineStep] = [
        shuttleOut,
        RoutineStep(id: "work", title: "Work", kind: .work, time: 510, endTime: 960, isDeparture: false),
        RoutineStep(id: "home", title: "Shuttle home", kind: .shuttle, time: 960, duration: 30)
    ]
    static let gym: [RoutineStep] = [
        shuttleOut,
        RoutineStep(id: "work", title: "Work", kind: .work, time: 510, endTime: 900, isDeparture: false),
        RoutineStep(id: "go", title: "Leave for gym", kind: .walk, time: 900, note: "Skip the shuttle today"),
        RoutineStep(id: "gym", title: "Gym", kind: .gym, time: 930, endTime: 1015, isDeparture: false),
        RoutineStep(id: "home", title: "Caltrain home", kind: .caltrain, timing: .firstAfter, time: 1035,
                    timetableID: "tHome", duration: 30, walkMinutes: 20)
    ]
    static let caltrain: [RoutineStep] = [
        RoutineStep(id: "out", title: "Caltrain to Sunnyvale", kind: .caltrain, timing: .lastBefore, time: 465,
                    timetableID: "tOut", duration: 30, walkMinutes: 10),
        RoutineStep(id: "vta-in", title: "VTA to the office", kind: .vta, timing: .afterPrevious, gap: 3, duration: 12),
        RoutineStep(id: "work", title: "Work", kind: .work, time: 510, endTime: 990, isDeparture: false),
        RoutineStep(id: "vta-out", title: "VTA to Sunnyvale station", kind: .vta, time: 990, duration: 15),
        RoutineStep(id: "home", title: "Caltrain home", kind: .caltrain, timing: .firstAfter, readyAfterPrevious: true,
                    timetableID: "tHome", duration: 30)
    ]
    /// A usual evening out before the train home.
    static let outing: [RoutineStep] = [
        shuttleOut,
        RoutineStep(id: "work", title: "Work", kind: .work, time: 510, endTime: 960, isDeparture: false),
        RoutineStep(id: "vta-mv", title: "VTA to Mountain View", kind: .vta, time: 960, duration: 25),
        RoutineStep(id: "hangout", title: "Hang out", kind: .hangout, timing: .afterPrevious, duration: 60, isDeparture: false),
        RoutineStep(id: "home", title: "Caltrain home", kind: .caltrain, timing: .firstAfter, readyAfterPrevious: true,
                    timetableID: "tHome", duration: 30)
    ]

    static func times(_ id: String) -> [Int] {
        switch id {
        case "tOut": return [420, 450, 480]
        case "tHome": return [1000, 1030, 1060, 1090]
        default: return []
        }
    }

    static func week(_ pattern: String = "shuttle,gym,gym,shuttle,caltrain") -> OneWeekMix {
        OneWeekMix(types: Array(DayTypes.builtIns.prefix(3)),
                   routines: ["shuttle": shuttle, "gym": gym, "caltrain": caltrain], pattern: pattern, times: times)
    }
}

final class OneDayPartsTests: XCTestCase {
    func testTakingADayApartAndBackKeepsTheOrder() {
        let morning = [RoutineStep(id: "gym", title: "Gym", kind: .gym, time: 400, duration: 40)] + Sample.shuttle
        for steps in [Sample.shuttle, Sample.gym, Sample.caltrain, Sample.outing, morning, []] {
            XCTAssertEqual(OneDayParts(steps).compose(), steps)
        }
    }

    func testParts() {
        let day = OneDayParts(Sample.gym)
        XCTAssertEqual(day.out.map(\.id), ["out"])
        XCTAssertEqual(day.go.map(\.id), ["go"])
        XCTAssertEqual(day.back.map(\.id), ["home"])
        XCTAssertEqual(day.place, .evening)
        XCTAssertEqual(OneDayParts(Sample.outing).after.map(\.id), ["vta-mv", "hangout"])
    }
}

final class OneWeekMixTests: XCTestCase {
    private func ways(_ mix: OneWeekMix, _ weekday: Int) -> [CommuteMode] {
        mix.travel(on: weekday).map { [$0.out, $0.back] } ?? []
    }

    func testReadingTheWeek() {
        let mix = Sample.week()
        XCTAssertEqual(ways(mix, 0), [.shuttle, .shuttle])
        XCTAssertEqual(ways(mix, 1), [.shuttle, .train])
        XCTAssertEqual(ways(mix, 4), [.train, .train])
        XCTAssertNil(mix.travel(on: 5))
        XCTAssertEqual(mix.training(on: 1), 930)
        XCTAssertNil(mix.training(on: 0))
        XCTAssertNil(mix.training(on: 6))
        XCTAssertEqual(mix.modes, [.shuttle, .train])
        XCTAssertEqual(mix.usualWorkEnd, 960)
    }

    func testTrainingOnUsesTheDayYouAlreadyHave() {
        var mix = Sample.week()
        mix.setTraining(930, on: 0)
        XCTAssertEqual(mix.pattern[0], "gym")
        XCTAssertEqual(mix.types.count, 3)
        // Off again: back to the shuttle you took before.
        mix.setTraining(nil, on: 0)
        XCTAssertEqual(mix.pattern[0], "shuttle")
        XCTAssertEqual(mix.types.count, 3)
        XCTAssertTrue(mix.backs.isEmpty)
    }

    func testTakingTrainingOffABuiltInGymDayBringsTheShuttleBack() {
        var mix = Sample.week()
        mix.setTraining(nil, on: 1)
        XCTAssertEqual(mix.pattern[1], "shuttle")
        XCTAssertEqual(mix.pattern[2], "gym", "The other gym day stays")
    }

    func testTrainingAtANewTimeCopiesTheDay() {
        var mix = Sample.week()
        mix.setTraining(1080, on: 4)
        XCTAssertEqual(mix.pattern[4], "mix-1")
        XCTAssertEqual(mix.routines["caltrain"], Sample.caltrain, "The day it came from is untouched")
        XCTAssertEqual(ways(mix, 4), [.train, .train])
        let steps = mix.steps(on: 4) ?? []
        XCTAssertEqual(steps.map(\.id), ["out", "vta-in", "work", "go", "gym", "home"])
        let day = RoutineResolver.resolve(steps, timesFor: Sample.times)
        XCTAssertEqual(day[2].end, 990, "Work still ends when it did")
        XCTAssertEqual(day[3].start, 1050, "Half an hour to get there, as on your other gym days")
        XCTAssertEqual(day[4].start, 1080)
        XCTAssertEqual(day[4].end, 1165)
        XCTAssertEqual(day[5].start, 1195, "No train that late: ready at 7:45 PM, plus ten minutes")

        // Moving it again changes the copy instead of making another.
        mix.setTraining(1110, on: 4)
        XCTAssertEqual(mix.pattern[4], "mix-1")
        XCTAssertEqual(mix.types.count, 4)
        XCTAssertEqual(mix.training(on: 4), 1110)

        mix.setTraining(nil, on: 4)
        XCTAssertEqual(mix.pattern[4], "caltrain")
    }

    func testTrainingEarlierThanWorkEndsShortensWork() {
        var mix = Sample.week()
        mix.setTraining(960, on: 0)
        let steps = mix.steps(on: 0) ?? []
        XCTAssertEqual(steps.first { $0.id == "work" }?.endTime, 930)
        XCTAssertEqual(steps.first { $0.id == "go" }?.time, 930)
        XCTAssertEqual(steps.first { $0.id == "go" }?.note, "", "The old note named a shuttle")
        XCTAssertEqual(ways(mix, 0), [.shuttle, .train])
    }

    func testTrainingBeforeAndDuringWork() {
        var mix = Sample.week()
        mix.setTraining(420, on: 0)
        XCTAssertEqual(mix.steps(on: 0)?.map(\.id), ["gym", "out", "work", "home"])
        XCTAssertEqual(ways(mix, 0), [.shuttle, .shuttle])
        XCTAssertEqual(mix.training(on: 0), 420)

        mix.setTraining(720, on: 0)
        let steps = mix.steps(on: 0) ?? []
        XCTAssertEqual(steps.map(\.id), ["out", "work", "gym", "work-2", "home"])
        XCTAssertEqual(steps[1].endTime, 720)
        XCTAssertEqual(steps[3].time, 805)
        XCTAssertEqual(steps[3].endTime, 960)

        mix.setTraining(nil, on: 0)
        XCTAssertEqual(mix.pattern[0], "shuttle")
    }

    func testTrainingOnADayOff() {
        var mix = Sample.week()
        mix.setTraining(600, on: 5)
        XCTAssertEqual(mix.training(on: 5), 600)
        XCTAssertNil(mix.travel(on: 5))
        XCTAssertEqual(mix.steps(on: 5)?.map(\.id), ["gym"])
        mix.setTraining(600, on: 6)
        XCTAssertEqual(mix.pattern[6], mix.pattern[5], "The same day is used twice, not copied")
        mix.setTraining(nil, on: 5)
        XCTAssertEqual(mix.pattern[5], DayPlanner.off)
        XCTAssertEqual(mix.training(on: 6), 600)
    }

    func testChangingOneSide() {
        var mix = Sample.week()
        mix.setTravel(out: .train, back: .shuttle, on: 4)
        let steps = mix.steps(on: 4) ?? []
        XCTAssertEqual(steps.map(\.id), ["out", "vta-in", "work", "home"])
        XCTAssertEqual(steps[2].endTime, 960, "Work ends when the shuttle leaves")
        XCTAssertEqual(steps[3], Sample.shuttle[2])
        XCTAssertEqual(mix.types.last?.name, "Train there, shuttle back")
    }

    func testTravelKeepsTraining() {
        var mix = Sample.week()
        mix.setTravel(out: .remote, back: .remote, on: 2)
        XCTAssertEqual(ways(mix, 2), [.remote, .remote])
        XCTAssertEqual(mix.training(on: 2), 930)
        XCTAssertEqual(mix.steps(on: 2)?.map(\.id), ["work", "gym"])
        XCTAssertEqual(ways(mix, 1), [.shuttle, .train], "Tuesday used the same day and stays")
        mix.setTravel(out: .shuttle, back: .train, on: 2)
        XCTAssertEqual(mix.pattern[2], "gym")
    }

    func testTravelOnADayOffAndBack() {
        var mix = Sample.week()
        mix.setTravel(out: .shuttle, back: .shuttle, on: 5)
        XCTAssertEqual(mix.pattern[5], "shuttle")
        mix.setOff(on: 5)
        XCTAssertEqual(mix.pattern[5], DayPlanner.off)
        mix.setOff(on: 1)
        XCTAssertNil(mix.travel(on: 1))
        XCTAssertEqual(mix.training(on: 1), 930)
    }

    func testAWayNoDayUsesYetComesFromSetup() {
        var mix = Sample.week()
        mix.answers.workStart = 510
        mix.answers.workEnd = 960
        mix.answers.driveMinutes = 40
        mix.answers.parkMinutes = 0
        XCTAssertFalse(mix.knows(.drive))
        mix.setTravel(out: .drive, back: .drive, on: 0)
        let steps = mix.steps(on: 0) ?? []
        XCTAssertEqual(steps.map(\.id), ["out", "work", "home"])
        XCTAssertEqual(steps[0].time, 470)
        XCTAssertEqual(steps[2].time, 960)
        XCTAssertTrue(mix.knows(.drive))
        // Longer drive, same arrival.
        mix.setMinutes(50, for: .drive)
        XCTAssertEqual(mix.steps(on: 0)?.first?.time, 460)
        XCTAssertEqual(mix.steps(on: 0)?.last?.duration, 50)
    }

    func testTurningTheTrainOffMovesItsDays() {
        var mix = Sample.week()
        mix.setModes([.shuttle])
        XCTAssertEqual(mix.modes, [.shuttle])
        XCTAssertEqual(mix.pattern[4], "shuttle")
        XCTAssertEqual(ways(mix, 1), [.shuttle, .shuttle])
        XCTAssertEqual(mix.training(on: 1), 930)
        XCTAssertTrue(mix.walksHome(on: 1), "The shuttle has left by the time you've trained")
        XCTAssertEqual(mix.pattern[1], mix.pattern[2])
    }

    func testOneDayDoesNotTouchTheWeek() {
        var mix = Sample.week()
        let id = mix.dayType(out: .shuttle, back: .train, from: "shuttle")
        XCTAssertEqual(id, "mix-1")
        XCTAssertEqual(mix.pattern, Sample.week().pattern)
        XCTAssertEqual(mix.routines[id]?.map(\.id), ["out", "work", "vta-out", "home"])
        XCTAssertEqual(mix.dayType(out: .shuttle, back: .train, from: "shuttle"), "mix-1", "Made once")
        XCTAssertEqual(mix.dayType(out: .train, back: .train, from: "shuttle"), "caltrain")
    }

    /// The three usual kinds of day and one made by hand.
    private func week(own: [RoutineStep], _ pattern: String) -> OneWeekMix {
        let info = DayTypeInfo(id: "own", name: "Own", short: "Own", color: .general)
        return OneWeekMix(types: Array(DayTypes.builtIns.prefix(3)) + [info],
                          routines: ["shuttle": Sample.shuttle, "gym": Sample.gym, "caltrain": Sample.caltrain, "own": own],
                          pattern: pattern, times: Sample.times)
    }

    func testTrainingFitsBetweenYourOwnPlans() {
        let own: [RoutineStep] = [
            RoutineStep(id: "market", title: "Market", kind: .other, time: 540, duration: 60, isDeparture: false),
            RoutineStep(id: "back", title: "Drive home", kind: .drive, timing: .afterPrevious, duration: 20)
        ]
        var mix = week(own: own, "shuttle,gym,gym,shuttle,caltrain,own")
        mix.setTraining(900, on: 5)
        XCTAssertEqual(mix.steps(on: 5)?.map(\.id), ["market", "back", "gym"])
        XCTAssertEqual(mix.training(on: 5), 900)
        mix.setTraining(nil, on: 5)
        XCTAssertEqual(mix.pattern[5], "own")
    }

    func testTrainingInALunchBreakKeepsTheAfternoon() {
        let own: [RoutineStep] = [
            Sample.shuttleOut,
            RoutineStep(id: "work", title: "Work", kind: .work, time: 510, endTime: 720, isDeparture: false),
            RoutineStep(id: "lunch", title: "Lunch out", kind: .other, time: 720, duration: 60, isDeparture: false),
            RoutineStep(id: "work-2", title: "Work", kind: .work, time: 780, endTime: 960, isDeparture: false),
            Sample.shuttle[2]
        ]
        var mix = week(own: own, "own,gym,gym,shuttle,caltrain")
        mix.setTraining(720, on: 0)
        let steps = mix.steps(on: 0) ?? []
        XCTAssertEqual(steps.map(\.id), ["out", "work", "lunch", "gym", "work-2", "home"])
        XCTAssertEqual(steps.first { $0.id == "work-2" }?.time, 805)
        XCTAssertEqual(steps.first { $0.id == "work-2" }?.endTime, 960)
    }

    func testTrainingKeepsItsTimeWhenTheWayThereGoes() {
        var own = Sample.gym
        own[2].duration = 30
        own[3].timing = .afterPrevious
        own[3].endTime = nil
        own[3].duration = 85
        var mix = week(own: own, "shuttle,own,gym,shuttle,caltrain")
        XCTAssertEqual(mix.training(on: 1), 930)
        mix.setTravel(out: .remote, back: .train, on: 1)
        XCTAssertEqual(mix.steps(on: 1)?.map(\.id), ["work", "gym", "home"])
        XCTAssertEqual(mix.training(on: 1), 930)
    }

    func testALateShuttleComesBackLate() {
        var own = Sample.shuttle
        own[0].time = 525
        own[1].time = 570
        own[1].endTime = 1050
        own[2].time = 1050
        var mix = week(own: own, "shuttle,own,gym,shuttle,shuttle")
        mix.setTraining(930, on: 1)
        XCTAssertEqual(mix.steps(on: 1)?.first?.time, 525)
        mix.setTraining(nil, on: 1)
        XCTAssertEqual(mix.pattern[1], "own")
    }

    func testDaysPickedForADateStayAndOthersAreDropped() {
        var mix = Sample.week()
        mix.setTraining(1080, on: 4)
        XCTAssertEqual(mix.pattern[4], "mix-1")
        mix.onDates = ["mix-1"]
        mix.setTraining(1110, on: 4)
        XCTAssertEqual(mix.pattern[4], "mix-2")
        XCTAssertEqual(mix.training(in: mix.routines["mix-1"] ?? [])?.start, 1080)
        mix.dropUnused(keeping: nil)
        XCTAssertEqual(mix.types.count, 5, "A date still uses it")
        mix.onDates = []
        mix.dropUnused(keeping: nil)
        XCTAssertEqual(mix.types.map(\.id), ["shuttle", "gym", "caltrain", "mix-2"])
        XCTAssertNil(mix.routines["mix-1"])
    }

    func testShuttleTimesAndWalk() {
        var mix = Sample.week()
        mix.setShuttle(out: 480, home: 990, ride: 40)
        XCTAssertEqual(mix.routines["shuttle"]?.map(\.time), [480, 510, 990])
        XCTAssertEqual(mix.routines["shuttle"]?[1].endTime, 990)
        XCTAssertEqual(mix.routines["gym"]?[0].duration, 40)
        XCTAssertEqual(mix.routines["gym"]?[1].endTime, 900)
        XCTAssertEqual(mix.routines["caltrain"], Sample.caltrain)
        mix.setWalk(15, for: .shuttle)
        XCTAssertEqual(mix.walk(for: .shuttle), 15)
        XCTAssertEqual(mix.walk(for: .train), 10)
        XCTAssertNil(mix.walk(for: .bus))
    }

    func testSavedText() {
        XCTAssertEqual(OneWeekMix.parse(modes: "shuttle,nope,drive"), [.shuttle, .drive])
        let backs: [Int: CommuteMode] = [3: .train, 0: .shuttle]
        XCTAssertEqual(OneWeekMix.text(of: backs), "0:shuttle,3:train")
        XCTAssertEqual(OneWeekMix.parse(backs: "0:shuttle,3:train"), backs)
    }
}

/// Through the real settings, from the original kinds of day.
final class DayMixSavingTests: XCTestCase {
    override func setUp() { clear() }
    override func tearDown() { clear() }

    private func clear() {
        resetPrefs()
        for key in [DayMix.modesKey, "pref.travelBacks"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    func testTrainingSavesAndUndoes() {
        XCTAssertNil(DayMix.training(on: 0))
        XCTAssertEqual(DayMix.training(on: 1), ClockTime(15, 30))
        let undo = DayMix.undoable { DayMix.setTraining(ClockTime(15, 30), on: 0) }
        XCTAssertEqual(UserDefaults.standard.string(forKey: "weekPattern"), "gym,gym,gym,shuttle,caltrain,off,off")
        undo()
        XCTAssertNil(UserDefaults.standard.string(forKey: "weekPattern"))
        XCTAssertNil(DayMix.training(on: 0))
    }

    func testANewKindOfDayIsSaved() {
        DayMix.setTraining(ClockTime(18, 0), on: 4)
        XCTAssertEqual(DayMix.training(on: 4), ClockTime(18, 0))
        XCTAssertEqual(DayTypes.all.count, 5)
        XCTAssertFalse(Routines.isCustomized(.caltrain), "The built-in day still follows your settings")
        XCTAssertEqual(DayMix.travel(on: 4)?.back, .train)
    }
}

final class OneCommuteTests: XCTestCase {
    private func trips(_ steps: [RoutineStep]) -> [OneCommute.Trip] { OneCommute.trips(for: steps, timesFor: Sample.times) }

    func testTripsOnATrainDay() {
        let day = trips(Sample.caltrain)
        XCTAssertEqual(day.map(\.way), [.toWork, .home])
        XCTAssertEqual(day[0].main?.start, 450)
        XCTAssertEqual(day[0].leaveBy, 440)
        XCTAssertEqual(day[0].arrives, 495)
        XCTAssertEqual(day[1].from, "Work")
        XCTAssertEqual(day[1].main?.id, "home", "Named after the train, not the ride to it")
        XCTAssertEqual(day[1].leaveBy, 990)
        XCTAssertEqual(day[1].arrives, 1060)
    }

    func testTripsOnAGymDay() {
        let day = trips(Sample.gym)
        XCTAssertEqual(day.map(\.way), [.toWork, .other, .home])
        XCTAssertEqual(day[1].to, "Gym")
        XCTAssertEqual(day[1].arrives, 930, "It has no length, so you're there when training starts")
        XCTAssertEqual(day[2].from, "Gym")
        XCTAssertEqual(day[2].leaveBy, 1040)
    }

    func testTheTripThatsNext() {
        let day = trips(Sample.shuttle)
        XCTAssertEqual(OneCommute.current(in: day, at: 480)?.way, .toWork, "Still on it")
        XCTAssertEqual(OneCommute.current(in: day, at: 495)?.way, .home)
        XCTAssertEqual(OneCommute.current(in: day, at: 480, done: ["out"])?.way, .home)
        XCTAssertNil(OneCommute.current(in: day, at: 990))
    }

    func testCountdown() {
        let ride = trips(Sample.shuttle)[0]   // leave 7:35, departs 7:45, there 8:15
        XCTAssertEqual(OneCommute.countdown(to: ride, at: -300), .leaveBy(455))
        XCTAssertEqual(OneCommute.countdown(to: ride, at: 394), .leaveBy(455))
        XCTAssertEqual(OneCommute.countdown(to: ride, at: 395), .leaveIn(minutes: 60))
        XCTAssertEqual(OneCommute.countdown(to: ride, at: 455), .leaveNow)
        XCTAssertEqual(OneCommute.countdown(to: ride, at: 465), .onTheWay(there: 495))
    }

    func testWords() {
        XCTAssertEqual(OneCommute.shortName("Caltrain home"), "Caltrain")
        XCTAssertEqual(OneCommute.shortName("Shuttle to work"), "Shuttle")
        XCTAssertEqual(OneCommute.shortName("Head home"), "On foot")
        XCTAssertEqual(OneCommute.shortName("Leave for gym"), "Leave for gym")
        XCTAssertEqual(OneCommute.status(delay: nil), "")
        XCTAssertEqual(OneCommute.status(delay: 1), ", on time")
        XCTAssertEqual(OneCommute.status(delay: 6), ", 6 min late")
        XCTAssertEqual(OneCommute.mealNote(minutesAfter: 5), "5 min after you get home")
        XCTAssertEqual(OneCommute.mealNote(minutesAfter: -20), "Waiting when you get home")
    }

    func testOtherDepartures() {
        let mix = Sample.week()
        let home = OneCommute.choices(for: .home, steps: Sample.gym, overrides: [:], mix: mix)
        XCTAssertEqual(home.map(\.departs), [1060, 1090])
        XCTAssertEqual(home.map(\.leaveBy), [1040, 1070])
        XCTAssertEqual(home.map(\.arrives), [1090, 1120])
        XCTAssertEqual(home.map(\.isOn), [true, false])

        // After picking the later one, the usual one is still there to go back to.
        let picked = OneCommute.choices(for: .home, steps: Sample.gym, overrides: ["home": StepOverride(time: 1090)], mix: mix)
        XCTAssertEqual(picked.map(\.departs), [1060, 1090])
        XCTAssertEqual(picked.map(\.isOn), [false, true])
    }

    func testOtherWays() {
        let mix = Sample.week()
        let there = OneCommute.choices(for: .toWork, steps: Sample.shuttle, overrides: [:], mix: mix)
        XCTAssertEqual(there.map(\.name), ["Shuttle", "Caltrain"])
        XCTAssertEqual(there.map(\.departs), [465, 450])
        XCTAssertEqual(there.map(\.leaveBy), [455, 440])
        XCTAssertEqual(there.last?.change, .mode(.train))
        XCTAssertEqual(there.map(\.isOn), [true, false])
    }

    func testTheWeek() {
        let mix = Sample.week()
        XCTAssertEqual(OneCommute.usualMode((0..<7).map { mix.travel(on: $0) }), .shuttle)
        XCTAssertNil(OneCommute.usualMode([nil]))
        XCTAssertNil(OneCommute.trainingNote(mix, train: "Caltrain"), "Friday goes home by train without a workout")
        XCTAssertEqual(OneCommute.trainingNote(Sample.week("shuttle,gym,gym,shuttle,off"), train: "Caltrain"),
                       "Days with a workout go home by Caltrain.")
        XCTAssertEqual(OneCommute.trainName(mix), "Caltrain")
    }
}
