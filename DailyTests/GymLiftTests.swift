import XCTest
@testable import Daily

/// The lift screen's logic: calories from the work, the treadmill, pausing, the Lock Screen workout and the figures.
final class GymLiftTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func set(_ exercise: String, _ index: Int, _ weight: Double, _ reps: Int, done: Bool = false, warmup: Bool = false) -> SetLog {
        let s = SetLog(exercise: exercise, index: index, weight: weight, reps: reps)
        s.isDone = done
        s.isWarmup = warmup
        return s
    }

    // MARK: Calories

    func testLiftingCaloriesComeFromTheSets() {
        // (0.0016 × 77.1 kg + 0.0050 × 61.2 kg) × 10 reps × 1.2
        XCTAssertEqual(Burn.perSet("Bench press", weight: 135, reps: 10, kind: .barbell, bodyLb: 170), 5.15, accuracy: 0.05)
        let one = [set("Bench press", 0, 135, 10, done: true)]
        let two = one + [set("Bench press", 1, 135, 10, done: true)]
        let planned = two + [set("Bench press", 2, 135, 10)]
        XCTAssertEqual(Burn.lifting(two, bodyLb: 170), Burn.lifting(one, bodyLb: 170) * 2, accuracy: 0.001)
        XCTAssertEqual(Burn.lifting(planned, bodyLb: 170), Burn.lifting(two, bodyLb: 170), accuracy: 0.001, "Only finished sets count")
        XCTAssertGreaterThan(Burn.perSet("Squat", weight: 135, reps: 10, bodyLb: 170), Burn.perSet("Bench press", weight: 135, reps: 10, bodyLb: 170))
        XCTAssertGreaterThan(Burn.perSet("Push-up", weight: 0, reps: 10, bodyLb: 200), Burn.perSet("Push-up", weight: 0, reps: 10, bodyLb: 150))
    }

    func testCaloriesDontGrowWithTheClock() {
        let session = WorkoutSession(templateName: "Chest", exercises: ["Bench press"])
        session.date = t0
        let early = Burn.estimate(for: session, until: t0.addingTimeInterval(600), weightLb: 170)
        let late = Burn.estimate(for: session, until: t0.addingTimeInterval(5400), weightLb: 170)
        XCTAssertEqual(early, 0)
        XCTAssertEqual(late, 0)
    }

    func testLiftKinds() {
        XCTAssertEqual(LiftCost.of("Leg curl"), .legExtension)
        XCTAssertEqual(LiftCost.of("Bulgarian split squat"), .squat)
        XCTAssertEqual(LiftCost.of("Kettlebell swing"), .swing)
        XCTAssertEqual(LiftCost.of("Pike push-up"), .pushUp)
        XCTAssertEqual(LiftCost.of("Incline dumbbell press"), .inclinePress)
        XCTAssertEqual(LiftCost.of("Tricep pushdown"), .triceps)
        XCTAssertEqual(LiftCost.of("Lat pulldown"), .pull)
        XCTAssertEqual(LiftCost.of("Farmer's carry"), .carry)
        XCTAssertEqual(LiftCost.of("Side plank"), .hold)
        XCTAssertEqual(GymUnits.weightFactor("Dumbbell bench press", kind: .dumbbell), 2)
        XCTAssertEqual(GymUnits.weightFactor("Goblet squat", kind: .dumbbell), 1)
        XCTAssertEqual(GymUnits.count(1, "Squat"), "1 rep")
        XCTAssertEqual(GymUnits.count(30, "Plank"), "30 sec")
    }

    // MARK: Treadmill

    func testTreadmillCaloriesFollowSpeedAndIncline() {
        // 3 mph at 12% for 30 minutes: 80.4 m/min × (0.1 + 1.8 × 0.12) = 25.4 ml/kg/min on top of resting.
        let hill = TreadmillStage(seconds: 1800, mph: 3, incline: 12)
        XCTAssertEqual(Treadmill.kcal(hill, kind: .inclineWalk, bodyLb: 170), 293.9, accuracy: 0.5)
        let flat = TreadmillStage(seconds: 1800, mph: 3, incline: 0)
        XCTAssertEqual(Treadmill.kcal(flat, kind: .inclineWalk, bodyLb: 170), 93.0, accuracy: 0.5)
        // 6 mph at 1% for 20 minutes uses the running equation.
        let run = TreadmillStage(seconds: 1200, mph: 6, incline: 1)
        XCTAssertEqual(Treadmill.kcal(run, kind: .run, bodyLb: 170), 259.2, accuracy: 0.5)
        XCTAssertFalse(Treadmill.isRunning(mph: 3.5, kind: .run))
        XCTAssertTrue(Treadmill.isRunning(mph: 4.5, kind: .run))
        XCTAssertFalse(Treadmill.isRunning(mph: 4.5, kind: .inclineWalk))
        XCTAssertTrue(Treadmill.isRunning(mph: 6, kind: .inclineWalk))
    }

    func testInclineAngleAndClimb() {
        XCTAssertEqual(Treadmill.degrees(12), 6.84, accuracy: 0.01)
        XCTAssertEqual(Treadmill.degrees(0), 0)
        let hill = TreadmillStage(seconds: 1800, mph: 3, incline: 12)
        XCTAssertEqual(hill.miles, 1.5, accuracy: 0.001)
        XCTAssertEqual(hill.climb, 943.6, accuracy: 1)
        XCTAssertEqual(Treadmill.snapIncline(12.3), 12.5)
        XCTAssertEqual(Treadmill.snapSpeed(3.04), 3)
    }

    func testChangingTheDialsStartsANewStretch() {
        var log = TreadmillLog(mph: 3, incline: 5)
        log.start(at: t0)
        log.setDials(mph: 3, incline: 10, at: t0.addingTimeInterval(300))
        log.stop(at: t0.addingTimeInterval(900))
        XCTAssertEqual(log.stages.map(\.incline), [5, 10])
        XCTAssertEqual(log.stages.map(\.seconds), [300, 600])
        XCTAssertFalse(log.isRunning)
        // Turning a dial for a few seconds doesn't leave crumbs.
        log.start(at: t0.addingTimeInterval(1000))
        log.setDials(mph: 3.5, incline: 10, at: t0.addingTimeInterval(1003))
        log.stop(at: t0.addingTimeInterval(1100))
        XCTAssertEqual(log.stages.count, 3)
        XCTAssertEqual(log.stages.last?.seconds, 100)
        XCTAssertEqual(log.seconds(at: t0.addingTimeInterval(2000)), 1000)
    }

    // MARK: Pausing

    func testPauseStopsTheClockAndTheTreadmill() {
        let session = WorkoutSession(templateName: "Cardio", exercises: [])
        session.date = t0
        session.cardioKindRaw = CardioKind.inclineWalk.rawValue
        session.editTreadmill(at: t0) { $0.start(at: t0) }
        session.pause(at: t0.addingTimeInterval(600))
        XCTAssertTrue(session.isPaused)
        XCTAssertFalse(session.treadmill.isRunning)
        XCTAssertEqual(session.activeSeconds(at: t0.addingTimeInterval(900)), 600, accuracy: 0.01)
        session.resume(at: t0.addingTimeInterval(900))
        XCTAssertTrue(session.treadmill.isRunning, "It was running, so it goes on")
        session.finish(at: t0.addingTimeInterval(1500))
        XCTAssertEqual(session.activeSeconds(), 1200, accuracy: 0.01)
        XCTAssertEqual(session.cardioMinutes, 20)
        XCTAssertEqual(session.treadmill.stages.count, 1, "Same speed and incline, one stretch")
        XCTAssertNotNil(session.caloriesBurned)
    }

    func testRestPausesAndStretches() {
        var rest = GymRest(start: t0, end: t0.addingTimeInterval(90), next: "", workout: "")
        XCTAssertEqual(rest.level(at: t0.addingTimeInterval(45)), 0.5, accuracy: 0.001)
        rest.pause(at: t0.addingTimeInterval(30))
        XCTAssertTrue(rest.isRunning(at: t0.addingTimeInterval(500)))
        XCTAssertEqual(rest.remaining(at: t0.addingTimeInterval(500)), 60, accuracy: 0.001)
        rest.resume(at: t0.addingTimeInterval(500))
        XCTAssertEqual(rest.end, t0.addingTimeInterval(560))
        XCTAssertEqual(rest.level(at: t0.addingTimeInterval(500)), 60.0 / 90, accuracy: 0.001)
        rest.setRemaining(120, at: t0.addingTimeInterval(500))
        XCTAssertEqual(rest.level(at: t0.addingTimeInterval(500)), 1, accuracy: 0.001)
    }

    // MARK: The Lock Screen workout

    private func live() -> GymLive {
        GymLive(session: t0, workout: "Chest day", restSeconds: 90, sets: [
            .init(exercise: "Bench press", index: -1, weight: 95, reps: 8, isWarmup: true, isDone: true),
            .init(exercise: "Bench press", index: 0, weight: 155, reps: 8),
            .init(exercise: "Bench press", index: 1, weight: 155, reps: 8),
            .init(exercise: "Plank", index: 0, weight: 0, reps: 30, isTimed: true)
        ], updated: t0)
    }

    func testLoggingFromTheLockScreen() {
        var gym = live()
        XCTAssertEqual(gym.nextLabel, "Bench press · 155 lb × 8")
        let first = gym.current!
        XCTAssertEqual(gym.position(of: first).number, 1)
        XCTAssertEqual(gym.position(of: first).count, 2)
        gym.adjust(by: 1, at: t0)
        let logged = gym.logCurrent(expecting: first.id, at: t0.addingTimeInterval(60))
        XCTAssertEqual(logged, PendingGymSet(session: t0, exercise: "Bench press", index: 0, reps: 9, date: t0.addingTimeInterval(60)))
        XCTAssertNil(gym.logCurrent(expecting: first.id, at: t0), "A second tap on the same button does nothing")
        XCTAssertEqual(gym.current?.index, 1)
        XCTAssertEqual(gym.reps, 8, "The next set starts from its own plan")
        _ = gym.logCurrent(expecting: gym.current!.id, at: t0)
        gym.adjust(by: 1, at: t0)
        XCTAssertEqual(gym.reps, 35, "Holds move in fives")
        XCTAssertEqual(gym.marks.map(\.done), [2, 0])
    }

    func testCardGoesFromLiftToRestToDone() {
        var gym = live()
        let rest = GymRest(start: t0, end: t0.addingTimeInterval(90), next: "", workout: "Chest day")
        let nothing = NowPlan.State(current: nil, next: nil)

        let lift = NowActivity.content(for: nothing, at: t0, gym: gym)
        XCTAssertEqual(lift?.itemID, NowActivity.gymItemID)
        XCTAssertEqual(lift?.gym?.phase, .lift)
        XCTAssertEqual(lift?.gym?.shortLoad, "155 × 8")
        XCTAssertEqual(lift?.gym?.setLabel, "Set 1 of 2")

        let resting = NowActivity.content(for: nothing, at: t0.addingTimeInterval(10), rest: rest, gym: gym)
        XCTAssertEqual(resting?.itemID, NowActivity.restItemID)
        XCTAssertEqual(resting?.gym?.phase, .rest)
        XCTAssertEqual(resting?.end, rest.end)
        XCTAssertEqual(resting?.gym?.setID, gym.current?.id, "Ready to log as soon as the rest runs out")

        gym.pause(at: t0.addingTimeInterval(20))
        XCTAssertEqual(NowActivity.content(for: nothing, at: t0.addingTimeInterval(60), gym: gym)?.gym?.phase, .paused)
        gym.resume(at: t0.addingTimeInterval(80))
        XCTAssertEqual(gym.clockStart, t0.addingTimeInterval(60))

        while let next = gym.current { _ = gym.logCurrent(expecting: next.id, at: t0) }
        XCTAssertEqual(NowActivity.content(for: nothing, at: t0, gym: gym)?.gym?.phase, .allDone)
        gym.finish = .init(at: t0, sets: 3, calories: 60, moved: "2,480 lb")
        XCTAssertEqual(NowActivity.content(for: nothing, at: t0, gym: gym)?.gym?.phase, .finished)
        XCTAssertNil(NowActivity.content(for: nothing, at: t0.addingTimeInterval(3600), gym: gym), "The result clears by itself")
        XCTAssertNil(NowActivity.content(for: nothing, at: t0.addingTimeInterval(5 * 3600), gym: live()), "So does a workout nobody finished")
    }

    func testCardFitsALiveActivity() throws {
        var sets: [GymLive.PlannedSet] = []
        for e in 0..<12 {
            for i in 0..<6 { sets.append(.init(exercise: "A long exercise name number \(e)", index: i, weight: 225, reps: 8, plates: [45, 45])) }
        }
        let gym = GymLive(session: t0, workout: "A very long workout", restSeconds: 90, sets: sets, updated: t0)
        let state = try XCTUnwrap(NowActivity.content(for: NowPlan.State(current: nil, next: nil), at: t0, gym: gym))
        XCTAssertLessThan(try JSONEncoder().encode(state).count, 3500, "Live Activities take 4 KB")
    }

    // MARK: Flow, plans and trends

    func testCurrentSetFollowsWhereYouJump() {
        let all = [set("Squat", -1, 95, 8, warmup: true), set("Squat", 0, 185, 5), set("Leg press", 0, 270, 10)]
        XCTAssertEqual(WorkoutFlow.current(exercises: ["Squat", "Leg press"], sets: all, picked: nil)?.index, -1)
        XCTAssertEqual(WorkoutFlow.current(exercises: ["Squat", "Leg press"], sets: all, picked: "Leg press")?.exercise, "Leg press")
        all[2].isDone = true
        XCTAssertEqual(WorkoutFlow.current(exercises: ["Squat", "Leg press"], sets: all, picked: "Leg press")?.exercise, "Squat")
    }

    func testCoachForBellsAndHolds() {
        let bell = [set("Kettlebell swing", 0, 35, 12, done: true), set("Kettlebell swing", 1, 35, 12, done: true)]
        XCTAssertEqual(Coach.target(lastSets: bell)?.weight, 44)
        let lighter = [set("Kettlebell press", 0, 26, 9, done: true)]
        XCTAssertEqual(Coach.target(lastSets: lighter)?.weight, 26)
        XCTAssertEqual(Coach.target(lastSets: lighter)?.reps, 10)
        XCTAssertEqual(Coach.target(lastSets: [set("Plank", 0, 0, 40, done: true)])?.reps, 45)
        XCTAssertEqual(Coach.plan(for: "Plank", last: []).map(\.reps), [30, 30, 30])
    }

    func testTrendInWords() {
        func point(_ day: Double, _ weight: Double, _ reps: Int) -> LiftPoint {
            let date = t0.addingTimeInterval(day * 86400)
            return LiftProgress.points(for: "Bench press", in: [LiftSet(exercise: "Bench press", session: date, weight: weight, reps: reps)])[0]
        }
        XCTAssertEqual(LiftTrend.make([]).text, "First time")
        XCTAssertEqual(LiftTrend.make([point(0, 135, 8), point(21, 150, 8)]).text, "Up 15 lb in 3 weeks")
        XCTAssertEqual(LiftTrend.make([point(0, 0, 8), point(7, 0, 11)]).text, "Up 3 reps in 1 week")
        XCTAssertEqual(LiftTrend.make([point(0, 135, 8), point(7, 135, 8)]).text, "Steady at 135 lb")
    }

    func testKettlebellKind() {
        XCTAssertEqual(LoadKind.guess("Kettlebell swing"), .kettlebell)
        XCTAssertEqual(LoadKind.guess("Gorilla row"), .kettlebell)
        XCTAssertEqual(LoadKind.guess("Air squat"), .bodyweight)
        XCTAssertNil(FormMove.match("Deadlift"), "The Romanian guide isn't how you deadlift")
        XCTAssertNil(FormMove.match("Gorilla row"))
    }

    // MARK: Figures

    func testEveryExerciseHasAFigure() {
        XCTAssertEqual(MoveLibrary.all.count, 67)
        for name in WorkoutFlow.library { XCTAssertEqual(MoveLibrary.match(name)?.name, name) }
        XCTAssertEqual(MoveLibrary.match("Weighted pull-ups")?.name, "Pull-up")
        XCTAssertEqual(MoveLibrary.match("RDL")?.name, "Romanian deadlift")
        XCTAssertNil(MoveLibrary.match("Underwater basket weaving"))
        XCTAssertTrue(Set(MoveLibrary.all.map(\.group)).isSubset(of: Set(MoveLibrary.groups)))
    }

    func testFiguresLoopAndStayTogether() {
        for move in MoveLibrary.all {
            XCTAssertGreaterThan(move.duration, 0.3, move.name)
            XCTAssertEqual(move.cues.count, 2, move.name)
            for step in 0...20 {
                let pose = move.pose(at: move.duration * Double(step) / 20)
                let j = MoveJoints(pose, front: move.front == true)
                for p in j.all {
                    XCTAssertTrue(p.x.isFinite && p.y.isFinite, move.name)
                    XCTAssertGreaterThan(p.y, -0.08, "\(move.name) goes through the floor")
                }
                if move.front != true {
                    XCTAssertEqual(MoveJoints.distance(j.hip, j.knee), MoveJoints.thigh, accuracy: 0.001, move.name)
                    XCTAssertEqual(MoveJoints.distance(j.hip, j.shoulder), MoveJoints.torso, accuracy: 0.001, move.name)
                }
            }
        }
    }
}
