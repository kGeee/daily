import Foundation

/// Bay Area transit from 511.org (free key from https://511.org/open-data/token): stops for an agency,
/// live departures between two stops, and the day's scheduled departures between them.
/// Departures are matched to the destination by trip, so expresses that skip your stop drop out and the
/// direction works either way (San Francisco → Mountain View or back).
enum Transit511 {
    /// A transit agency 511 covers (`id` is its 511 operator id).
    struct Agency: Identifiable, Hashable {
        let id: String
        let name: String
        let symbol: String

        static let caltrain = Agency(id: "CT", name: "Caltrain", symbol: "tram.fill")
        static let vta = Agency(id: "SC", name: "VTA", symbol: "lightrail.fill")
        static let bart = Agency(id: "BA", name: "BART", symbol: "tram.fill")
        static let muni = Agency(id: "SF", name: "Muni", symbol: "cablecar.fill")
        static let samtrans = Agency(id: "SM", name: "SamTrans", symbol: "bus.fill")
        static let acTransit = Agency(id: "AC", name: "AC Transit", symbol: "bus.fill")
        static let all = [caltrain, vta, bart, muni, samtrans, acTransit]

        static func named(_ id: String) -> Agency {
            all.first { $0.id == id } ?? Agency(id: id, name: id, symbol: "bus.fill")
        }
    }

    /// A station or stop by name, with every 511 stop code under that name (platforms, directions).
    struct Station: Identifiable, Hashable {
        let name: String
        let stopIDs: [String]
        var id: String { name }
    }

    /// One vehicle calling at one stop.
    struct Visit: Equatable {
        var journey: String?
        var line: String
        var destination: String
        var direction: String
        var scheduled: Date
        var expected: Date?
        var time: Date { expected ?? scheduled }
    }

    /// A ride from your stop to where you're going.
    struct Trip: Identifiable, Equatable {
        var id: String { (journey ?? line) + "@" + String(Int(scheduled.timeIntervalSince1970)) }
        var journey: String?
        var line: String
        var destination: String
        var scheduled: Date
        var expected: Date?
        /// When it reaches your stop, if known.
        var arrives: Date?

        var departs: Date { expected ?? scheduled }
        /// Minutes late (positive) or early (negative); nil when there's no live estimate.
        var delayMinutes: Int? {
            guard let expected else { return nil }
            return Int((expected.timeIntervalSince(scheduled) / 60).rounded())
        }
        var rideMinutes: Int? {
            arrives.map { max(0, Int(($0.timeIntervalSince(departs) / 60).rounded())) }
        }
    }

    enum Failure: LocalizedError {
        case noKey, noStop, server(String)
        var errorDescription: String? {
            switch self {
            case .noKey: return "Add a free 511.org key in Commute settings to see live times."
            case .noStop: return "Pick where you're leaving from."
            case .server(let message): return message
            }
        }
    }

    // MARK: Requests

    private static func get(_ path: String, query: [URLQueryItem]) async throws -> Any {
        guard let key = Keychain.read(Keychain.fiveOneOne), !key.isEmpty else { throw Failure.noKey }
        var components = URLComponents(string: "https://api.511.org/transit/" + path)
        components?.queryItems = [URLQueryItem(name: "api_key", value: key),
                                  URLQueryItem(name: "format", value: "json")] + query
        guard let url = components?.url else { throw Failure.server("Bad request.") }
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw Failure.server(http.statusCode == 401 ? "511 didn't accept the key."
                                 : http.statusCode == 429 ? "511 is busy (too many requests). Try again in a minute."
                                 : "511 returned an error (\(http.statusCode)).")
        }
        return try json(from: data)
    }

    /// 511 responses start with a byte-order mark.
    static func json(from data: Data) throws -> Any {
        var body = data
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        return try JSONSerialization.jsonObject(with: body)
    }

    private static var stopCache: [String: [Station]] = [:]

    /// Every stop for an agency, grouped by name. Cached for the session (VTA has thousands).
    static func stations(agency: String = Agency.caltrain.id) async throws -> [Station] {
        if let cached = await MainActor.run(body: { stopCache[agency] }) { return cached }
        let json = try await get("stops", query: [URLQueryItem(name: "operator_id", value: agency)])
        let list = parseStops(json, agency: agency)
        await MainActor.run { stopCache[agency] = list }
        return list
    }

    /// Live departures from `route.fromStops` that reach `route.toStops`, soonest first.
    static func liveTrips(_ route: TransitRoute, now: Date = .now) async throws -> [Trip] {
        guard !route.fromStops.isEmpty else { throw Failure.noStop }
        let origin = try await monitored(agency: route.agency, stops: route.fromStops)
        var destination: [Visit] = []
        if !route.toStops.isEmpty {
            destination = (try? await monitored(agency: route.agency, stops: route.toStops)) ?? []
        }
        return trips(origin: origin, destination: destination,
                     fallbackDirection: route.fallbackDirection)
            .filter { $0.departs > now.addingTimeInterval(-60) }
    }

    /// Today's scheduled departures from `route.fromStops` that reach `route.toStops`.
    static func scheduledTrips(_ route: TransitRoute) async throws -> [Trip] {
        guard !route.fromStops.isEmpty else { throw Failure.noStop }
        let origin = try await timetabled(agency: route.agency, stops: route.fromStops)
        var destination: [Visit] = []
        if !route.toStops.isEmpty {
            destination = (try? await timetabled(agency: route.agency, stops: route.toStops)) ?? []
        }
        return trips(origin: origin, destination: destination, fallbackDirection: route.fallbackDirection)
    }

    private static func monitored(agency: String, stops: [String]) async throws -> [Visit] {
        var all: [Visit] = []
        for stop in stops {
            let json = try await get("StopMonitoring", query: [URLQueryItem(name: "agency", value: agency),
                                                               URLQueryItem(name: "stopCode", value: stop)])
            all += parseMonitoring(json)
        }
        return all
    }

    private static func timetabled(agency: String, stops: [String]) async throws -> [Visit] {
        var all: [Visit] = []
        for stop in stops {
            let json = try await get("stoptimetable", query: [URLQueryItem(name: "OperatorRef", value: agency),
                                                              URLQueryItem(name: "MonitoringRef", value: stop)])
            all += parseTimetable(json)
        }
        return all
    }

    // MARK: Parsing (pure, tested)

    static func parseStops(_ json: Any, agency: String) -> [Station] {
        var grouped: [String: [String]] = [:]
        for point in dictionaries(find("ScheduledStopPoint", in: json)) {
            guard let id = (point["id"] as? String) ?? (point["id"] as? Int).map(String.init),
                  let rawName = point["Name"] as? String else { continue }
            let name = agency == Agency.caltrain.id ? cleanCaltrainName(rawName) : rawName.trimmingCharacters(in: .whitespaces)
            grouped[name, default: []].append(id)
        }
        return grouped.map { Station(name: $0.key, stopIDs: $0.value.sorted()) }.sorted { $0.name < $1.name }
    }

    static func cleanCaltrainName(_ raw: String) -> String {
        var name = raw
        for word in [" Caltrain Station", " Caltrain", " Station", " Northbound", " Southbound", " NB", " SB"] {
            name = name.replacingOccurrences(of: word, with: "", options: .caseInsensitive)
        }
        return name.trimmingCharacters(in: .whitespaces)
    }

    static func parseMonitoring(_ json: Any) -> [Visit] {
        dictionaries(find("MonitoredStopVisit", in: json)).compactMap { visit in
            guard let journey = visit["MonitoredVehicleJourney"] as? [String: Any] else { return nil }
            return visitFrom(journey: journey, call: journey["MonitoredCall"] as? [String: Any] ?? [:])
        }
    }

    static func parseTimetable(_ json: Any) -> [Visit] {
        dictionaries(find("TimetabledStopVisit", in: json)).compactMap { visit in
            guard let journey = visit["TargetedVehicleJourney"] as? [String: Any] else { return nil }
            return visitFrom(journey: journey, call: journey["TargetedCall"] as? [String: Any] ?? [:])
        }
    }

    private static func visitFrom(journey: [String: Any], call: [String: Any]) -> Visit? {
        guard let aimed = parseDate(call["AimedDepartureTime"] as? String)
                ?? parseDate(call["AimedArrivalTime"] as? String) else { return nil }
        let expected = parseDate(call["ExpectedDepartureTime"] as? String) ?? parseDate(call["ExpectedArrivalTime"] as? String)
        let framed = journey["FramedVehicleJourneyRef"] as? [String: Any]
        let ref = (framed?["DatedVehicleJourneyRef"] as? String) ?? (journey["DatedVehicleJourneyRef"] as? String)
        let line = (journey["PublishedLineName"] as? String) ?? (journey["LineRef"] as? String) ?? ""
        return Visit(journey: ref.flatMap { $0.isEmpty ? nil : $0 }, line: line,
                     destination: journey["DestinationName"] as? String ?? "",
                     direction: (journey["DirectionRef"] as? String ?? "").uppercased(),
                     scheduled: aimed, expected: expected)
    }

    /// Matches each departure at your stop with the same vehicle at your destination, keeping only
    /// those that get there afterwards. With no destination data, falls back to a direction filter.
    static func trips(origin: [Visit], destination: [Visit], fallbackDirection: String?) -> [Trip] {
        var arrivals: [String: [Visit]] = [:]
        for d in destination { if let j = d.journey { arrivals[j, default: []].append(d) } }

        let canJoin = !arrivals.isEmpty && origin.contains { $0.journey != nil }
        var result: [Trip] = []
        var seen = Set<String>()
        for o in origin {
            let arrive: Date?
            if canJoin {
                guard let j = o.journey,
                      let match = arrivals[j]?.filter({ $0.time > o.time }).min(by: { $0.time < $1.time }) else { continue }
                arrive = match.time
            } else {
                if let dir = fallbackDirection, !dir.isEmpty, !o.direction.hasPrefix(dir) { continue }
                arrive = nil
            }
            let key = (o.journey ?? o.line) + "|" + String(Int(o.scheduled.timeIntervalSince1970))
            guard seen.insert(key).inserted else { continue }
            result.append(Trip(journey: o.journey, line: o.line, destination: o.destination,
                               scheduled: o.scheduled, expected: o.expected, arrives: arrive))
        }
        return result.sorted { $0.departs < $1.departs }
    }

    /// Departure times (minutes after midnight) and the typical ride for a timetable.
    static func summary(_ trips: [Trip], calendar: Calendar = .current) -> (times: [Int], rideMinutes: Int?) {
        let times = Array(Set(trips.map { t -> Int in
            let c = calendar.dateComponents([.hour, .minute], from: t.scheduled)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        })).sorted()
        let rides = trips.compactMap(\.rideMinutes).sorted()
        return (times, rides.isEmpty ? nil : rides[rides.count / 2])
    }

    // MARK: Helpers

    /// Finds the first value for `key` anywhere in the JSON.
    static func find(_ key: String, in json: Any) -> Any? {
        if let dict = json as? [String: Any] {
            if let value = dict[key] { return value }
            for value in dict.values { if let found = find(key, in: value) { return found } }
        } else if let array = json as? [Any] {
            for value in array { if let found = find(key, in: value) { return found } }
        }
        return nil
    }

    /// 511 sends a single object instead of a one-item array.
    static func dictionaries(_ value: Any?) -> [[String: Any]] {
        if let list = value as? [[String: Any]] { return list }
        if let one = value as? [String: Any] { return [one] }
        return []
    }

    static func parseDate(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }
}

/// Caltrain stations from San Francisco (north) to Gilroy (south), for working out which way you ride.
enum CaltrainLine {
    static let stations = [
        "San Francisco", "22nd Street", "Bayshore", "South San Francisco", "San Bruno", "Millbrae", "Broadway",
        "Burlingame", "San Mateo", "Hayward Park", "Hillsdale", "Belmont", "San Carlos", "Redwood City", "Atherton",
        "Menlo Park", "Palo Alto", "Stanford", "California Avenue", "San Antonio", "Mountain View", "Sunnyvale",
        "Lawrence", "Santa Clara", "College Park", "San Jose Diridon", "Tamien", "Capitol", "Blossom Hill",
        "Morgan Hill", "San Martin", "Gilroy"
    ]

    private static func key(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Position along the line, matching names loosely ("San Jose Diridon", "SF", "Cal Ave").
    static func index(of name: String) -> Int? {
        let k = key(name)
        guard !k.isEmpty else { return nil }
        let aliases = ["sf": "sanfrancisco", "4thking": "sanfrancisco", "calave": "californiaavenue",
                       "sanjose": "sanjosediridon", "diridon": "sanjosediridon", "mv": "mountainview"]
        let target = aliases[k] ?? k
        var best: (index: Int, length: Int)?
        for (i, station) in stations.enumerated() {
            let s = key(station)
            if s == target { return i }
            if target.contains(s) || s.contains(target), s.count > (best?.length ?? 0) { best = (i, s.count) }
        }
        return best?.index
    }

    /// "S" going toward San Jose, "N" toward San Francisco; nil if either name isn't a station.
    static func direction(from: String, to: String) -> String? {
        guard let a = index(of: from), let b = index(of: to), a != b else { return nil }
        return b > a ? "S" : "N"
    }
}
