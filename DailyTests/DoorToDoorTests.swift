import XCTest
@testable import Daily

final class DoorToDoorTests: XCTestCase {
    override func setUp() { resetPrefs() }
    override func tearDown() { resetPrefs() }

    /// Walk 6 min → VTA light rail → walk 2 → Caltrain → walk 9, as Google's Routes API returns it.
    private let sample = """
    {"routes":[{"duration":"4380s","legs":[{"steps":[
      {"travelMode":"WALK","staticDuration":"240s"},
      {"travelMode":"WALK","staticDuration":"120s"},
      {"travelMode":"TRANSIT","staticDuration":"900s","transitDetails":{
        "stopDetails":{"departureStop":{"name":"Old Ironsides"},"arrivalStop":{"name":"Mountain View"},
          "departureTime":"2026-10-27T14:52:00Z","arrivalTime":"2026-10-27T15:08:00Z"},
        "headsign":"Mountain View","stopCount":7,
        "transitLine":{"agencies":[{"name":"VTA"}],"name":"Orange Line","nameShort":"Orange","vehicle":{"type":"LIGHT_RAIL"}}}},
      {"travelMode":"WALK","staticDuration":"120s"},
      {"travelMode":"TRANSIT","staticDuration":"2700s","transitDetails":{
        "stopDetails":{"departureStop":{"name":"Mountain View Caltrain Station"},"arrivalStop":{"name":"San Francisco Caltrain Station"},
          "departureTime":"2026-10-27T15:14:00Z","arrivalTime":"2026-10-27T16:01:00Z"},
        "headsign":"San Francisco","stopCount":9,
        "transitLine":{"agencies":[{"name":"Caltrain"}],"name":"Local","vehicle":{"type":"COMMUTER_TRAIN"}}}},
      {"travelMode":"WALK","staticDuration":"540s"}
    ]}]},
    {"duration":"5400s","legs":[{"steps":[
      {"travelMode":"WALK","staticDuration":"180s"},
      {"travelMode":"TRANSIT","transitDetails":{
        "stopDetails":{"departureStop":{"name":"A"},"arrivalStop":{"name":"B"},
          "departureTime":"2026-10-27T14:40:00Z","arrivalTime":"2026-10-27T16:10:00Z"},
        "transitLine":{"agencies":[{"name":"SamTrans"}],"nameShort":"ECR","vehicle":{"type":"BUS"}}}}
    ]}]}]}
    """

    private func options() throws -> [TransitOption] {
        TransitDirections.parse(try JSONSerialization.jsonObject(with: Data(sample.utf8)))
    }

    func testParsesLegsAndMergesWalks() throws {
        let o = try options()
        XCTAssertEqual(o.count, 2)
        XCTAssertEqual(o[0].minutes, 73)
        XCTAssertEqual(o[0].legs.map(\.kind), [.walk, .vta, .walk, .caltrain, .walk])
        XCTAssertEqual(o[0].legs[0].minutes, 6, "Two walking steps in a row become one")
        XCTAssertEqual(o[0].legs[1].title, "VTA Orange")
        XCTAssertEqual(o[0].legs[1].minutes, 16, "Ride time comes from the stop times")
        XCTAssertEqual(o[0].legs[3].from, "Mountain View Caltrain Station")
        XCTAssertEqual(o[0].legs[3].stopCount, 9)
        XCTAssertEqual(o[0].transfers, 1)
        XCTAssertEqual(o[0].walkMinutes, 17)
        XCTAssertEqual(o[0].leaves, Transit511.parseDate("2026-10-27T14:46:00Z"))
        XCTAssertEqual(o[0].arrives, Transit511.parseDate("2026-10-27T16:10:00Z"))
        XCTAssertEqual(o[1].legs[1].kind, .bus)
    }

    func testRouteBecomesTripLegs() throws {
        let legs = try options()[0].tripLegs(destination: "Home")
        XCTAssertEqual(legs.map(\.kind), [.vta, .caltrain, .walk])
        XCTAssertEqual(legs[0].transfer, 8, "Walk to the first stop plus a 2-minute buffer")
        XCTAssertEqual(legs[1].transfer, 4, "The 2-minute change plus the buffer")
        XCTAssertEqual(legs[0].route?.agency, "SC")
        XCTAssertEqual(legs[1].route?.agency, "CT")
        XCTAssertEqual(legs[1].route?.from, "Mountain View Caltrain Station")
        XCTAssertEqual(legs[2].minutes, 9)
        XCTAssertEqual(legs[2].to, "Home")
        XCTAssertNil(try options()[1].tripLegs(destination: "Work")[0].route?.fromStops.first)
    }

    func testBadges() throws {
        let o = try options()
        let arriving = TransitOption.badges(o, arriveBy: true)
        XCTAssertEqual(arriving[0], ["Leave latest", "Shortest"])
        let leaving = TransitOption.badges(o, arriveBy: false)
        XCTAssertEqual(leaving[0]?.first, "Arrive first")
        XCTAssertEqual(leaving[1], ["Fewest transfers", "Least walking"])
    }

    func testRequestBody() {
        let home = SavedPlace(address: "1 Market St, San Francisco")
        let work = SavedPlace(address: "Office", latitude: 37.4, longitude: -122.05)
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let body = TransitDirections.body(from: home, to: work, when: .arriveBy(when), preference: .fewerTransfers,
                                          modes: ["BUS"])
        XCTAssertEqual(body["travelMode"] as? String, "TRANSIT")
        XCTAssertEqual((body["origin"] as? [String: Any])?["address"] as? String, "1 Market St, San Francisco")
        XCTAssertNotNil((body["destination"] as? [String: Any])?["location"])
        XCTAssertEqual(body["arrivalTime"] as? String, ISO8601DateFormatter().string(from: when))
        XCTAssertNil(body["departureTime"])
        let prefs = body["transitPreferences"] as? [String: Any]
        XCTAssertEqual(prefs?["routingPreference"] as? String, "FEWER_TRANSFERS")
        XCTAssertEqual(prefs?["allowedTravelModes"] as? [String], ["BUS"])
        let plain = TransitDirections.body(from: home, to: work, when: .departAt(when), preference: .best, modes: [])
        XCTAssertNil(plain["transitPreferences"])
        XCTAssertNotNil(plain["departureTime"])
    }

    func testSmallHelpers() {
        XCTAssertEqual(TransitDirections.seconds("1234s"), 1234)
        XCTAssertEqual(TransitDirections.seconds(nil), 0)
        XCTAssertEqual(TransitDirections.kind(forVehicle: "HEAVY_RAIL"), .caltrain)
        XCTAssertEqual(TransitDirections.kind(forVehicle: "TRAM"), .vta)
        XCTAssertEqual(TransitDirections.agency511("Santa Clara Valley Transportation Authority"), "SC")
        XCTAssertEqual(TransitDirections.agency511("Bay Area Rapid Transit"), "BA")
        XCTAssertNil(TransitDirections.agency511("Google Shuttle"))
    }

    func testStopNamesMatch511() {
        let stations = [Transit511.Station(name: "Mountain View", stopIDs: ["70211", "70212"]),
                        Transit511.Station(name: "San Francisco", stopIDs: ["70011", "70012"]),
                        Transit511.Station(name: "South San Francisco", stopIDs: ["70041"]),
                        Transit511.Station(name: "Sand Hill & Santa Cruz", stopIDs: ["1"])]
        XCTAssertEqual(StopMatcher.match("Mountain View Caltrain Station", in: stations)?.name, "Mountain View")
        XCTAssertEqual(StopMatcher.match("San Francisco Caltrain", in: stations)?.name, "San Francisco")
        XCTAssertEqual(StopMatcher.match("Sand Hill and Santa Cruz", in: stations)?.name, "Sand Hill & Santa Cruz")
        XCTAssertNil(StopMatcher.match("Nowhere", in: stations))
        let route = StopMatcher.resolve(TransitRoute(agency: "CT", from: "Mountain View Caltrain Station",
                                                     to: "San Francisco Caltrain Station"), stations: stations)
        XCTAssertEqual(route.fromStops, ["70211", "70212"])
        XCTAssertEqual(route.toStops, ["70011", "70012"])
    }

    func testReplacingTheWayThereKeepsTheRest() {
        let steps = [RoutineStep(id: "out", title: "Shuttle", kind: .shuttle),
                     RoutineStep(id: "work", title: "Work", kind: .work),
                     RoutineStep(id: "gym", title: "Gym", kind: .gym),
                     RoutineStep(id: "home", title: "Caltrain", kind: .caltrain)]
        XCTAssertEqual(TripPlanner.removingTravel(from: steps, direction: .arriveBy).map(\.id), ["work", "gym", "home"])
        XCTAssertEqual(TripPlanner.removingTravel(from: steps, direction: .leaveAfter).map(\.id), ["out", "work", "gym"])
    }

    func testNextCommuteSkipsWeekends() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let fridayEvening = cal.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 18))!
        let next = CommuteTimes.nextCommute(at: 9 * 60, now: fridayEvening, calendar: cal)
        let parts = cal.dateComponents([.month, .day, .hour], from: next)
        XCTAssertEqual([parts.month, parts.day, parts.hour], [11, 2, 9])
        let mondayMorning = cal.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 7))!
        XCTAssertEqual(cal.component(.day, from: CommuteTimes.nextCommute(at: 9 * 60, now: mondayMorning, calendar: cal)), 2)
    }

    func testSavedPlacesRoundTrip() {
        SavedPlaces.set(SavedPlace(title: "Home", address: "1 Main St", latitude: 37, longitude: -122), SavedPlaces.homeKey)
        XCTAssertEqual(SavedPlaces.home.address, "1 Main St")
        XCTAssertEqual(SavedPlaces.home.latitude, 37)
        XCTAssertFalse(SavedPlaces.work.isSet)
    }
}
