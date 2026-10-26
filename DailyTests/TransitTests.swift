import XCTest
@testable import Daily

final class TransitTests: XCTestCase {
    override func setUp() { resetPrefs() }
    override func tearDown() { resetPrefs() }

    private func date(_ hhmm: String) -> Date {
        Transit511.parseDate("2026-10-26T" + hhmm + ":00-07:00")!
    }

    private var pacific: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }

    private func visit(_ journey: String?, _ hhmm: String, direction: String = "S") -> Transit511.Visit {
        Transit511.Visit(journey: journey, line: "Local", destination: "San Jose", direction: direction,
                         scheduled: date(hhmm), expected: nil)
    }

    // MARK: Matching departures to the destination

    func testOnlyTripsThatReachTheDestinationAfterLeaving() {
        let origin = [visit("A", "08:00"), visit("B", "08:10"), visit("C", "08:20"), visit("D", "09:00")]
        // B is an express that skips the destination; D passes it before reaching you (other direction).
        let destination = [visit("A", "08:40"), visit("C", "08:50"), visit("D", "08:30")]
        let trips = Transit511.trips(origin: origin, destination: destination, fallbackDirection: nil)
        XCTAssertEqual(trips.map(\.journey), ["A", "C"])
        XCTAssertEqual(trips[0].rideMinutes, 40)
    }

    func testFallsBackToDirectionWithoutDestinationData() {
        let origin = [visit("A", "08:00", direction: "S"), visit("B", "08:05", direction: "N")]
        let trips = Transit511.trips(origin: origin, destination: [], fallbackDirection: "N")
        XCTAssertEqual(trips.map(\.journey), ["B"])
        XCTAssertNil(trips[0].arrives)
    }

    func testDelay() {
        var v = visit("A", "08:00")
        v.expected = date("08:06")
        let trip = Transit511.trips(origin: [v], destination: [], fallbackDirection: nil)[0]
        XCTAssertEqual(trip.delayMinutes, 6)
        XCTAssertEqual(trip.departs, date("08:06"))
    }

    func testSummaryGivesTimesAndTypicalRide() {
        let origin = [visit("A", "08:00"), visit("C", "08:20"), visit("E", "09:00")]
        let destination = [visit("A", "08:40"), visit("C", "08:50"), visit("E", "09:35")]
        let s = Transit511.summary(Transit511.trips(origin: origin, destination: destination, fallbackDirection: nil),
                                   calendar: pacific)
        XCTAssertEqual(s.times, [480, 500, 540])
        XCTAssertEqual(s.rideMinutes, 35)
    }

    // MARK: Parsing 511 responses

    func testParsesStopMonitoringWithByteOrderMarkAndSingleVisit() throws {
        let text = """
        {"ServiceDelivery":{"StopMonitoringDelivery":{"MonitoredStopVisit":{"MonitoredVehicleJourney":{
          "LineRef":"Local","DirectionRef":"S","PublishedLineName":"Local Weekday","DestinationName":"San Jose Diridon",
          "FramedVehicleJourneyRef":{"DataFrameRef":"2026-10-26","DatedVehicleJourneyRef":"121"},
          "MonitoredCall":{"AimedDepartureTime":"2026-10-26T15:00:00Z","ExpectedDepartureTime":"2026-10-26T15:03:00Z"}}}}}}
        """
        let data = Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
        let visits = Transit511.parseMonitoring(try Transit511.json(from: data))
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits[0].journey, "121")
        XCTAssertEqual(visits[0].direction, "S")
        XCTAssertEqual(visits[0].line, "Local Weekday")
        XCTAssertEqual(visits[0].time.timeIntervalSince(visits[0].scheduled), 180)
    }

    func testParsesStopTimetable() throws {
        let text = """
        {"Siri":{"ServiceDelivery":{"StopTimetableDelivery":{"TimetabledStopVisit":[
          {"MonitoringRef":"70011","TargetedVehicleJourney":{"LineRef":"L1","DirectionRef":"N",
            "FramedVehicleJourneyRef":{"DatedVehicleJourneyRef":"102"},
            "TargetedCall":{"AimedArrivalTime":"2026-10-26T06:00:00-07:00","AimedDepartureTime":"2026-10-26T06:01:00-07:00"}}},
          {"MonitoringRef":"70011","TargetedVehicleJourney":{"LineRef":"L1","DirectionRef":"N",
            "TargetedCall":{"AimedDepartureTime":"bad"}}}
        ]}}}}
        """
        let visits = Transit511.parseTimetable(try Transit511.json(from: Data(text.utf8)))
        XCTAssertEqual(visits.count, 1, "Visits without a readable time are skipped")
        XCTAssertEqual(visits[0].journey, "102")
        XCTAssertEqual(visits[0].line, "L1")
        XCTAssertEqual(visits[0].scheduled, Transit511.parseDate("2026-10-26T06:01:00-07:00"))
    }

    func testParsesStopsGroupedByName() {
        let json: [String: Any] = ["Contents": ["dataObjects": ["ScheduledStopPoint": [
            ["id": "70011", "Name": "San Francisco Caltrain Station Northbound"],
            ["id": "70012", "Name": "San Francisco Caltrain Station Southbound"],
            ["id": "70211", "Name": "Mountain View Caltrain"]
        ]]]]
        let stations = Transit511.parseStops(json, agency: "CT")
        XCTAssertEqual(stations.map(\.name), ["Mountain View", "San Francisco"])
        XCTAssertEqual(stations[1].stopIDs, ["70011", "70012"])
        let vta = Transit511.parseStops(json, agency: "SC")
        XCTAssertEqual(vta.count, 3, "Other agencies keep their stop names as they are")
    }

    // MARK: Caltrain direction

    func testCaltrainDirectionBothWays() {
        XCTAssertEqual(CaltrainLine.direction(from: "San Francisco", to: "Mountain View"), "S")
        XCTAssertEqual(CaltrainLine.direction(from: "Mountain View", to: "San Francisco"), "N")
        XCTAssertEqual(CaltrainLine.direction(from: "SF", to: "San Jose"), "S")
        XCTAssertEqual(CaltrainLine.index(of: "South San Francisco"), 3)
        XCTAssertEqual(CaltrainLine.index(of: "San Francisco"), 0)
        XCTAssertNil(CaltrainLine.direction(from: "Mountain View", to: "Mountain View"))
        XCTAssertNil(CaltrainLine.direction(from: "Nowhere", to: "Sunnyvale"))
    }

    func testRouteReverseAndFallbackDirection() {
        let route = TransitRoute(agency: "CT", from: "San Francisco", fromStops: ["70012"],
                                 to: "Mountain View", toStops: ["70212"])
        XCTAssertEqual(route.fallbackDirection, "S")
        XCTAssertEqual(route.reversed.from, "Mountain View")
        XCTAssertEqual(route.reversed.fromStops, ["70212"])
        XCTAssertEqual(route.reversed.fallbackDirection, "N")
        XCTAssertNil(TransitRoute(agency: "SC", from: "A", to: "B").fallbackDirection)
    }

    func testOlderTimetablesStillDecodeAndUseHomeStation() throws {
        UserDefaults.standard.set("San Francisco", forKey: Pref.liveStationName)
        UserDefaults.standard.set("70011,70012", forKey: Pref.liveHomeStops)
        UserDefaults.standard.set("70221,70222", forKey: Pref.liveSunnyvaleStops)
        let old = #"[{"id":"fromSunnyvale","name":"Caltrain Sunnyvale → home","live":"sunnyvaleToHome"}]"#
        let tables = try JSONDecoder().decode([Timetable].self, from: Data(old.utf8))
        XCTAssertNil(tables[0].route)
        let route = try XCTUnwrap(tables[0].liveRoute)
        XCTAssertEqual(route.from, "Sunnyvale")
        XCTAssertEqual(route.to, "San Francisco")
        XCTAssertEqual(route.fromStops, ["70221", "70222"])
        XCTAssertEqual(route.fallbackDirection, "N")
    }

    // MARK: Routines: arriving in time for the next step

    func testTrainThenLightRailLinesUpForWork() {
        let steps = [
            RoutineStep(id: "ct", title: "Caltrain to Mountain View", kind: .caltrain, timing: .inTimeForNext,
                        gap: 4, timetableID: "ct", duration: 45, walkMinutes: 10),
            RoutineStep(id: "vta", title: "VTA to the office", kind: .vta, timing: .inTimeForNext,
                        timetableID: "vta", duration: 15),
            RoutineStep(id: "work", title: "Work", kind: .work, timing: .fixed, time: 540, endTime: 1020, isDeparture: false)
        ]
        let times: (String) -> [Int] = { $0 == "ct" ? [420, 450, 480] : $0 == "vta" ? [500, 515, 530] : [] }
        let r = RoutineResolver.resolve(steps, timesFor: times)
        // VTA must arrive by 9:00 → leave by 8:45 → the 8:35. Caltrain must reach MV by 7:46 → the 7:30.
        XCTAssertEqual(r.map(\.start), [450, 515, 540])
        XCTAssertEqual(r[0].nextAlternative, 420)
        XCTAssertFalse(r[0].isEstimate)
        XCTAssertEqual(r[1].end, 530)
    }

    func testInTimeForNextWithoutTimetableJustStartsInTime() {
        let steps = [
            RoutineStep(id: "walk", title: "Walk", kind: .walk, timing: .inTimeForNext, gap: 2, duration: 10),
            RoutineStep(id: "work", title: "Work", kind: .work, timing: .fixed, time: 540, isDeparture: false)
        ]
        XCTAssertEqual(RoutineResolver.resolve(steps).map(\.start), [528, 540])
    }

    func testOneDayChangeStillWins() {
        let steps = [
            RoutineStep(id: "walk", title: "Walk", kind: .walk, timing: .inTimeForNext, duration: 10),
            RoutineStep(id: "work", title: "Work", kind: .work, timing: .fixed, time: 540, isDeparture: false)
        ]
        let r = RoutineResolver.resolve(steps, overrides: ["walk": StepOverride(time: 500)])
        XCTAssertEqual(r[0].start, 500)
    }

    // MARK: Trip planner

    private var morningLegs: [TripLeg] {
        [TripLeg(kind: .caltrain, from: "San Francisco", to: "Mountain View", minutes: 45, transfer: 10,
                 route: TransitRoute(agency: "CT", from: "San Francisco", to: "Mountain View")),
         TripLeg(kind: .vta, from: "Mountain View", to: "Office", minutes: 15, transfer: 4,
                 route: TransitRoute(agency: "SC", from: "Mountain View", to: "Office")),
         TripLeg(kind: .walk, from: "Office stop", to: "Office", minutes: 3, transfer: 0)]
    }

    func testTripToWorkWorksBackwards() {
        let plan = TripPlanner.build(morningLegs, direction: .arriveBy, anchor: 540)
        XCTAssertEqual(plan.steps.count, 3)
        XCTAssertEqual(plan.timetables.count, 2, "Only train and light rail get timetables")
        XCTAssertTrue(plan.steps.allSatisfy { $0.timing == .inTimeForNext })
        XCTAssertEqual(plan.steps.map(\.gap), [4, 0, 0], "The gap after a leg is the next leg's transfer")
        XCTAssertEqual(plan.steps[0].walkMinutes, 10)
        XCTAssertEqual(plan.steps[0].timetableID, plan.timetables[0].id)
        XCTAssertEqual(plan.timetables[0].name, "Caltrain: San Francisco → Mountain View")
        XCTAssertEqual(plan.timetables[1].route?.agency, "SC")
        XCTAssertEqual(plan.steps.map(\.time), [473, 522, 537], "Rough times back from 9:00 when nothing follows")
        XCTAssertEqual(plan.steps[1].title, "VTA to Office")
    }

    func testTripHomeCatchesTheNextOne() {
        let back = TripPlanner.returnTrip(morningLegs)
        XCTAssertEqual(back.map(\.kind), [.walk, .vta, .caltrain])
        XCTAssertEqual(back[2].from, "Mountain View")
        XCTAssertEqual(back[2].route?.to, "San Francisco")
        XCTAssertEqual(back.map(\.transfer), [0, 0, 4], "The 4-min change at Mountain View stays with the Caltrain leg")
        let plan = TripPlanner.build(back, direction: .leaveAfter, anchor: 1020)
        XCTAssertEqual(plan.steps.map(\.timing), [.afterPrevious, .firstAfter, .firstAfter])
        XCTAssertTrue(plan.steps[1].readyAfterPrevious)
        XCTAssertEqual(plan.steps[0].walkMinutes, 0, "Walking legs use the gap instead of a leave-by")

        let work = RoutineStep(id: "work", title: "Work", kind: .work, timing: .fixed, time: 540, endTime: 1020, isDeparture: false)
        let ids = plan.timetables.map(\.id)
        let r = RoutineResolver.resolve([work] + plan.steps) { id in
            id == ids[0] ? [1040, 1050] : id == ids[1] ? [1060, 1080] : []
        }
        // Walk 5:00–5:03; VTA → the 5:20, off at 5:35; change takes 4 min → the 5:40 Caltrain.
        XCTAssertEqual(r.map(\.start), [540, 1020, 1040, 1060])
    }

    func testWhereTripsGoInTheRoutine() {
        let steps = [RoutineStep(id: "a", title: "Gym", kind: .gym),
                     RoutineStep(id: "work", title: "Work", kind: .work),
                     RoutineStep(id: "b", title: "Dinner", kind: .other)]
        XCTAssertEqual(TripPlanner.insertionIndex(in: steps, direction: .arriveBy), 1)
        XCTAssertEqual(TripPlanner.insertionIndex(in: steps, direction: .leaveAfter), 2)
        XCTAssertEqual(TripPlanner.insertionIndex(in: [], direction: .leaveAfter), 0)
    }
}
