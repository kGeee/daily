import XCTest
import simd
@testable import Daily

final class GymProgressTests: XCTestCase {
    private let d1 = Date(timeIntervalSince1970: 1_700_000_000)
    private var d2: Date { d1.addingTimeInterval(86_400 * 3) }

    func testOneRepMaxEstimate() {
        XCTAssertEqual(OneRepMax.estimate(weight: 100, reps: 1), 100)
        XCTAssertEqual(OneRepMax.estimate(weight: 150, reps: 10), 200, accuracy: 0.001)
        XCTAssertEqual(OneRepMax.estimate(weight: 0, reps: 12), 0)
    }

    func testPointsAndRecordsPerWorkout() {
        let sets = [
            LiftSet(exercise: "Bench press", session: d1, weight: 135, reps: 8),
            LiftSet(exercise: "Bench press", session: d1, weight: 135, reps: 7),
            LiftSet(exercise: "Bench press", session: d2, weight: 140, reps: 8),
            LiftSet(exercise: "Squat", session: d2, weight: 185, reps: 5)
        ]
        let points = LiftProgress.points(for: "Bench press", in: sets)
        XCTAssertEqual(points.map(\.date), [d1, d2])
        XCTAssertEqual(points[0].topWeight, 135)
        XCTAssertEqual(points[0].topReps, 8)
        XCTAssertEqual(points[0].volume, 135 * 15)
        let records = LiftProgress.records(points)
        XCTAssertEqual(records.heaviest?.weight, 140)
        XCTAssertEqual(records.best1RM?.date, d2)
        XCTAssertEqual(records.bestVolume?.date, d1)
    }

    func testSummariesNewestFirstWithChange() {
        let sets = [
            LiftSet(exercise: "Bench press", session: d1, weight: 135, reps: 8),
            LiftSet(exercise: "Bench press", session: d2, weight: 150, reps: 8),
            LiftSet(exercise: "Pull-up", session: d1, weight: 0, reps: 8),
        ]
        let s = LiftProgress.summaries(sets)
        XCTAssertEqual(s.map(\.exercise), ["Bench press", "Pull-up"])
        XCTAssertEqual(s[0].change ?? 0, OneRepMax.estimate(weight: 150, reps: 8) - OneRepMax.estimate(weight: 135, reps: 8), accuracy: 0.001)
        XCTAssertTrue(s[1].isBodyweight)
        XCTAssertNil(s[1].change)
        XCTAssertEqual(LiftProgress.describe([sets[2]]), "8 reps")
    }

    func testWarmupsDontCountTowardTargetsOrVolume() {
        let warm = SetLog(exercise: "Squat", index: -1, weight: 95, reps: 10)
        warm.isWarmup = true
        warm.isDone = true
        let work = SetLog(exercise: "Squat", index: 0, weight: 185, reps: 10)
        work.isDone = true
        XCTAssertEqual(Coach.volume([warm, work]), 1850)
        XCTAssertEqual(Coach.target(lastSets: [warm, work])?.weight, 190)
        XCTAssertTrue(LiftProgress.sets(from: [warm, work]).allSatisfy { $0.weight == 185 })
    }

    func testPlatesPerSide() {
        XCTAssertNil(Plates.perSide(total: 45))
        XCTAssertEqual(Plates.perSide(total: 135)?.plates, [45])
        XCTAssertEqual(Plates.perSide(total: 185)?.plates, [45, 25])
        XCTAssertEqual(Plates.perSide(total: 230)?.plates, [45, 45, 2.5])
        XCTAssertEqual(Plates.perSide(total: 136)?.leftover ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(Plates.label(total: 185), "45 + 25 a side")
    }

    func testWarmupRampIsBelowWorkWeight() {
        let plan = Warmup.plan(workWeight: 225, kind: .barbell)
        XCTAssertEqual(plan.first?.weight, 45)
        XCTAssertTrue(plan.allSatisfy { $0.weight < 225 })
        XCTAssertEqual(plan.map(\.weight), plan.map(\.weight).sorted())
        XCTAssertTrue(Warmup.plan(workWeight: 0, kind: .barbell).isEmpty)
        XCTAssertTrue(Warmup.plan(workWeight: 50, kind: .bodyweight).isEmpty)
        XCTAssertTrue(Warmup.plan(workWeight: 30, kind: .dumbbell).allSatisfy { $0.weight < 30 && $0.weight > 0 })
    }

    func testLoadKindGuesses() {
        XCTAssertEqual(LoadKind.guess("Pull-up"), .bodyweight)
        XCTAssertNotEqual(LoadKind.guess("Weighted pull-up"), .bodyweight)
        XCTAssertEqual(LoadKind.guess("Incline dumbbell press"), .dumbbell)
        XCTAssertEqual(LoadKind.guess("Lat pulldown"), .machine)
        XCTAssertEqual(LoadKind.guess("Bench press"), .barbell)
        let defaults = UserDefaults(suiteName: "GymProgressTests")!
        defaults.removePersistentDomain(forName: "GymProgressTests")
        LoadKind.set(.dumbbell, for: "Bench press", defaults: defaults)
        XCTAssertEqual(LoadKind.of("Bench press", defaults: defaults), .dumbbell)
    }

    func testNextSetLabelAndIndexes() {
        let a = SetLog(exercise: "Squat", index: 0, weight: 185, reps: 5); a.isDone = true
        let b = SetLog(exercise: "Squat", index: 1, weight: 185, reps: 5)
        let c = SetLog(exercise: "Pull-up", index: 0, weight: 0, reps: 8)
        XCTAssertEqual(WorkoutFlow.nextSetLabel(exercises: ["Squat", "Pull-up"], sets: [a, b, c]), "Squat · 185 × 5")
        b.isDone = true
        XCTAssertEqual(WorkoutFlow.nextSetLabel(exercises: ["Squat", "Pull-up"], sets: [a, b, c]), "Pull-up · 8 reps")
        let w = SetLog(exercise: "Squat", index: -1, weight: 95, reps: 8); w.isWarmup = true
        XCTAssertEqual(WorkoutFlow.nextIndex([w, a, b]), 2)
    }

    func testSuggestionsSkipWhatsInTheWorkout() {
        let s = WorkoutFlow.suggestions(query: "press", yours: ["Leg press"], exclude: ["Bench press"])
        XCTAssertEqual(s.first, "Leg press")
        XCTAssertFalse(s.contains("Bench press"))
        XCTAssertTrue(s.allSatisfy { $0.lowercased().contains("press") })
    }

    func testSessionExerciseEdits() {
        let session = WorkoutSession(templateName: "Back", exercises: ["Row", "Curl"])
        session.addExercise("Face pull")
        session.addExercise("Row")
        XCTAssertEqual(session.exercises, ["Row", "Curl", "Face pull"])
        session.moveExercise("Face pull", by: -1)
        XCTAssertEqual(session.exercises, ["Row", "Face pull", "Curl"])
        session.swapExercise("Curl", for: "Hammer curl")
        XCTAssertEqual(session.exercises.last, "Hammer curl")
        _ = session.removeExercise("Row")
        XCTAssertEqual(session.exercises, ["Face pull", "Hammer curl"])
    }

    func testHealthWorkoutKind() {
        XCTAssertEqual(HealthWorkoutKind.from(liftedSets: true, cardioMinutes: 20, cardioKind: "run"), .strength)
        XCTAssertEqual(HealthWorkoutKind.from(liftedSets: false, cardioMinutes: 30, cardioKind: "inclineWalk"), .walking)
        XCTAssertEqual(HealthWorkoutKind.from(liftedSets: false, cardioMinutes: 30, cardioKind: ""), .mixedCardio)
        XCTAssertEqual(HealthWorkoutKind.from(liftedSets: false, cardioMinutes: 0, cardioKind: ""), .strength)
    }

    func testRestTakesOverTheNowCard() {
        let now = Date()
        let rest = GymRest(start: now, end: now.addingTimeInterval(90), next: "Squat · 185 × 5", workout: "Legs day")
        let state = NowPlan.State(current: nil, next: nil)
        let content = NowActivity.content(for: state, at: now.addingTimeInterval(10), rest: rest)
        XCTAssertEqual(content?.itemID, NowActivity.restItemID)
        XCTAssertEqual(content?.nextTitle, "Squat · 185 × 5")
        XCTAssertNil(NowActivity.content(for: state, at: now.addingTimeInterval(100), rest: rest))
    }

    // MARK: Form guide

    func testFormMatching() {
        XCTAssertEqual(FormMove.match("Back squat"), .squat)
        XCTAssertEqual(FormMove.match("Romanian deadlift"), .rdl)
        XCTAssertEqual(FormMove.match("Incline dumbbell press"), .bench)
        XCTAssertEqual(FormMove.match("Chin-up"), .pullUp)
        XCTAssertEqual(FormMove.match("Bicep curl"), .curl)
        XCTAssertNil(FormMove.match("Leg curl"))
        XCTAssertNil(FormMove.match("Seated cable row"))
        XCTAssertNil(FormMove.match("Leg press"))
    }

    func testSkeletonKeepsBoneLengthsAndAnchors() {
        for move in FormMove.allCases {
            for t in stride(from: 0.0, through: 1.0, by: 0.25) {
                let pose = FormPose.mix(move.start, move.end, t)
                let s = move.skeleton(at: t)
                XCTAssertEqual(simd_length(s.knee - s.ankle), FormSkeleton.shin, accuracy: 1e-6)
                XCTAssertEqual(simd_length(s.wrist - s.elbow), FormSkeleton.forearm, accuracy: 1e-4, "\(move)")
                XCTAssertEqual(simd_length(s.elbow - s.shoulder), FormSkeleton.upperArm, accuracy: 1e-4, "\(move)")
                switch pose.anchor {
                case .ankle: XCTAssertEqual(simd_length(s.ankle - pose.at), 0, accuracy: 1e-9)
                case .wrist: XCTAssertEqual(simd_length(s.wrist - pose.at), 0, accuracy: 1e-9, "\(move)")
                case .hip: XCTAssertEqual(simd_length(s.hip - pose.at), 0, accuracy: 1e-9)
                }
            }
        }
    }

    func testPushUpHandsStayPlanted() {
        let hand = FormMove.pushUp.skeleton(at: 0).wrist
        for t in stride(from: 0.0, through: 1.0, by: 0.1) {
            XCTAssertEqual(simd_length(FormMove.pushUp.skeleton(at: t).wrist - hand), 0, accuracy: 0.01)
        }
    }

    func testPosesStayAboveTheFloor() {
        for move in FormMove.allCases {
            for t in stride(from: 0.0, through: 1.0, by: 0.1) {
                for p in move.skeleton(at: t).all { XCTAssertGreaterThan(p.y, -0.02, "\(move) at \(t)") }
            }
        }
    }

    func testRepLoopEasesAndReturns() {
        let m = FormMove.squat
        XCTAssertEqual(m.blend(at: 0), 0)
        XCTAssertEqual(m.blend(at: m.tempo.there + 0.1), 1)
        let cycle = m.tempo.there + 0.4 + m.tempo.back + 0.6
        XCTAssertEqual(m.blend(at: cycle), 0, accuracy: 1e-9)
    }
}
