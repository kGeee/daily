import Foundation

/// A saved address (home, work) with coordinates when known.
struct SavedPlace: Codable, Hashable {
    var title: String = ""
    var address: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil

    var isSet: Bool { !address.trimmingCharacters(in: .whitespaces).isEmpty }
    var label: String { title.isEmpty ? address : title }
}

enum SavedPlaces {
    static let homeKey = "pref.place.home"
    static let workKey = "pref.place.work"

    static func load(_ key: String, defaults: UserDefaults = .standard) -> SavedPlace {
        guard let data = defaults.data(forKey: key),
              let place = try? JSONDecoder().decode(SavedPlace.self, from: data) else { return SavedPlace() }
        return place
    }

    static func set(_ place: SavedPlace, _ key: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(place) { defaults.set(data, forKey: key) }
    }

    static var home: SavedPlace { load(homeKey) }
    static var work: SavedPlace { load(workKey) }
}

/// Door-to-door transit routes (walk, bus, light rail, train…) from Google's Routes API, using the
/// Google key from Settings → Maps & ratings (the "Routes API" must be enabled for it).
enum TransitDirections {
    enum Preference: String, CaseIterable, Identifiable {
        case best, fewerTransfers, lessWalking
        var id: String { rawValue }
        var title: String {
            switch self {
            case .best: return "Fastest"
            case .fewerTransfers: return "Fewer transfers"
            case .lessWalking: return "Less walking"
            }
        }
        var google: String? {
            switch self {
            case .best: return nil
            case .fewerTransfers: return "FEWER_TRANSFERS"
            case .lessWalking: return "LESS_WALKING"
            }
        }
    }

    /// Either arrive by, or leave at.
    enum When: Equatable {
        case arriveBy(Date)
        case departAt(Date)
    }

    enum Failure: LocalizedError {
        case noKey, noPlaces, server(String)
        var errorDescription: String? {
            switch self {
            case .noKey: return "Add a Google key in Settings → Maps & ratings, with the Routes API turned on for it."
            case .noPlaces: return "Add your home and work addresses first."
            case .server(let message): return message
            }
        }
    }

    // MARK: Request

    static func body(from: SavedPlace, to: SavedPlace, when: When, preference: Preference,
                     modes: [String]) -> [String: Any] {
        var body: [String: Any] = [
            "origin": waypoint(from),
            "destination": waypoint(to),
            "travelMode": "TRANSIT",
            "computeAlternativeRoutes": true
        ]
        let iso = ISO8601DateFormatter()
        switch when {
        case .arriveBy(let date): body["arrivalTime"] = iso.string(from: date)
        case .departAt(let date): body["departureTime"] = iso.string(from: date)
        }
        var prefs: [String: Any] = [:]
        if let p = preference.google { prefs["routingPreference"] = p }
        if !modes.isEmpty { prefs["allowedTravelModes"] = modes }
        if !prefs.isEmpty { body["transitPreferences"] = prefs }
        return body
    }

    private static func waypoint(_ place: SavedPlace) -> [String: Any] {
        if let lat = place.latitude, let lng = place.longitude {
            return ["location": ["latLng": ["latitude": lat, "longitude": lng]]]
        }
        return ["address": place.address]
    }

    static let fieldMask = "routes.duration,routes.legs.steps.travelMode,routes.legs.steps.staticDuration,"
        + "routes.legs.steps.distanceMeters,routes.legs.steps.transitDetails"

    static func routes(from: SavedPlace, to: SavedPlace, when: When, preference: Preference = .best,
                       modes: [String] = []) async throws -> [TransitOption] {
        guard let key = Keychain.read(PlaceSearch.googleAccount), !key.isEmpty else { throw Failure.noKey }
        guard from.isSet, to.isSet else { throw Failure.noPlaces }
        guard let url = URL(string: "https://routes.googleapis.com/directions/v2:computeRoutes") else {
            throw Failure.server("Bad request.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue(fieldMask, forHTTPHeaderField: "X-Goog-FieldMask")
        request.httpBody = try JSONSerialization.data(withJSONObject: body(from: from, to: to, when: when,
                                                                          preference: preference, modes: modes))
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let message = ((json as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
            if http.statusCode == 403 {
                throw Failure.server("Google refused the request. Turn on the Routes API for your key in Google Cloud Console."
                                     + (message.map { " (" + $0 + ")" } ?? ""))
            }
            throw Failure.server(message ?? "Google returned an error (\(http.statusCode)).")
        }
        let options = parse(json)
        if options.isEmpty { throw Failure.server("No transit routes found for that time.") }
        return options
    }

    // MARK: Parsing (pure, tested)

    static func parse(_ json: Any) -> [TransitOption] {
        let routes = ((json as? [String: Any])?["routes"] as? [[String: Any]]) ?? []
        return routes.enumerated().compactMap { index, route in
            var legs: [TransitOption.Leg] = []
            for leg in (route["legs"] as? [[String: Any]]) ?? [] {
                for step in (leg["steps"] as? [[String: Any]]) ?? [] {
                    let seconds = seconds(step["staticDuration"] as? String)
                    if let transit = step["transitDetails"] as? [String: Any] {
                        legs.append(transitLeg(transit, seconds: seconds))
                    } else {
                        // Walking (consecutive walking steps merge into one).
                        let minutes = max(1, Int((Double(seconds) / 60).rounded()))
                        if let last = legs.last, last.kind == .walk {
                            legs[legs.count - 1].minutes += minutes
                        } else {
                            legs.append(TransitOption.Leg(kind: .walk, minutes: minutes))
                        }
                    }
                }
            }
            guard !legs.isEmpty else { return nil }
            let total = seconds(route["duration"] as? String)
            return TransitOption(id: index, minutes: max(1, Int((Double(total) / 60).rounded())), legs: legs)
        }
    }

    private static func transitLeg(_ t: [String: Any], seconds: Int) -> TransitOption.Leg {
        let stops = t["stopDetails"] as? [String: Any] ?? [:]
        let line = t["transitLine"] as? [String: Any] ?? [:]
        let vehicle = line["vehicle"] as? [String: Any] ?? [:]
        let agency = ((line["agencies"] as? [[String: Any]])?.first?["name"] as? String) ?? ""
        let departs = Transit511.parseDate(stops["departureTime"] as? String)
        let arrives = Transit511.parseDate(stops["arrivalTime"] as? String)
        var minutes = max(1, Int((Double(seconds) / 60).rounded()))
        if let departs, let arrives { minutes = max(1, Int((arrives.timeIntervalSince(departs) / 60).rounded())) }
        return TransitOption.Leg(
            kind: kind(forVehicle: vehicle["type"] as? String ?? ""),
            minutes: minutes,
            line: (line["nameShort"] as? String) ?? (line["name"] as? String) ?? "",
            agency: agency,
            from: (stops["departureStop"] as? [String: Any])?["name"] as? String ?? "",
            to: (stops["arrivalStop"] as? [String: Any])?["name"] as? String ?? "",
            departs: departs, arrives: arrives,
            stopCount: t["stopCount"] as? Int ?? 0,
            headsign: t["headsign"] as? String ?? "",
            color: line["color"] as? String)
    }

    static func kind(forVehicle type: String) -> StepKind {
        switch type.uppercased() {
        case "BUS", "INTERCITY_BUS", "TROLLEYBUS", "SHARE_TAXI": return .bus
        case "TRAM", "LIGHT_RAIL", "MONORAIL", "CABLE_CAR", "FUNICULAR": return .vta
        case "FERRY": return .other
        default: return .caltrain   // COMMUTER_TRAIN, HEAVY_RAIL, RAIL, SUBWAY, METRO_RAIL…
        }
    }

    /// "1234s" → 1234.
    static func seconds(_ text: String?) -> Int {
        guard var t = text else { return 0 }
        if t.hasSuffix("s") { t.removeLast() }
        return Int(Double(t) ?? 0)
    }

    /// 511 operator id for a Google agency name, when 511 covers it.
    static func agency511(_ name: String) -> String? {
        let n = name.lowercased()
        if n.contains("caltrain") { return "CT" }
        if n.contains("vta") || n.contains("santa clara valley") { return "SC" }
        if n.contains("bart") || n.contains("bay area rapid") { return "BA" }
        if n.contains("muni") || n.contains("sfmta") || n.contains("san francisco municipal") { return "SF" }
        if n.contains("samtrans") { return "SM" }
        if n.contains("ac transit") || n.contains("alameda-contra costa") { return "AC" }
        return nil
    }
}

/// One way to get there.
struct TransitOption: Identifiable, Equatable {
    struct Leg: Equatable {
        var kind: StepKind
        var minutes: Int
        var line: String = ""
        var agency: String = ""
        var from: String = ""
        var to: String = ""
        var departs: Date? = nil
        var arrives: Date? = nil
        var stopCount: Int = 0
        var headsign: String = ""
        var color: String? = nil

        var isWalk: Bool { kind == .walk }

        /// "Bus 22", "Caltrain Local", "Walk 6 min".
        var title: String {
            if isWalk { return "Walk \(minutes) min" }
            let name = agency.isEmpty ? kind.title : agency
            return line.isEmpty ? name : name + " " + line
        }
    }

    var id: Int
    var minutes: Int
    var legs: [Leg]

    var rides: [Leg] { legs.filter { !$0.isWalk } }
    var transfers: Int { max(0, rides.count - 1) }
    var walkMinutes: Int { legs.filter(\.isWalk).reduce(0) { $0 + $1.minutes } }

    /// Leave the door / arrive at the door, from the first and last ride and the walks around them.
    var leaves: Date? {
        guard let i = legs.firstIndex(where: { !$0.isWalk }), let departs = legs[i].departs else { return nil }
        let walk = legs[..<i].reduce(0) { $0 + $1.minutes }
        return departs.addingTimeInterval(-Double(walk * 60))
    }

    var arrives: Date? {
        guard let i = legs.lastIndex(where: { !$0.isWalk }), let arrives = legs[i].arrives else { return nil }
        let walk = legs[(i + 1)...].reduce(0) { $0 + $1.minutes }
        return arrives.addingTimeInterval(Double(walk * 60))
    }

    /// Turns the route into trip legs for a routine: walks become the "time to get to the stop" of the
    /// ride after them; a walk at the end stays its own leg. A buffer is added to each transfer.
    func tripLegs(destination: String, buffer: Int = 2) -> [TripLeg] {
        var result: [TripLeg] = []
        var pendingWalk = 0
        for leg in legs {
            if leg.isWalk {
                pendingWalk += leg.minutes
                continue
            }
            var trip = TripLeg(kind: leg.kind, from: leg.from, to: leg.to, minutes: leg.minutes,
                               transfer: pendingWalk + (result.isEmpty && pendingWalk == 0 ? 0 : buffer))
            if let agency = TransitDirections.agency511(leg.agency) {
                trip.route = TransitRoute(agency: agency, from: leg.from, to: leg.to)
            }
            result.append(trip)
            pendingWalk = 0
        }
        if pendingWalk > 0 {
            result.append(TripLeg(kind: .walk, from: result.last?.to ?? "", to: destination,
                                  minutes: pendingWalk, transfer: 0))
        }
        if result.isEmpty {
            result.append(TripLeg(kind: .walk, to: destination, minutes: max(1, walkMinutes), transfer: 0))
        }
        return result
    }

    /// Short labels for the best options: fastest arrival, fewest transfers, least walking.
    static func badges(_ options: [TransitOption], arriveBy: Bool) -> [Int: [String]] {
        guard options.count > 1 else { return [:] }
        var out: [Int: [String]] = [:]
        func add(_ id: Int?, _ text: String) { if let id { out[id, default: []].append(text) } }
        if arriveBy {
            // Leaving latest is best when you have to be there by a time.
            add(options.max { ($0.leaves ?? .distantPast) < ($1.leaves ?? .distantPast) }?.id, "Leave latest")
        } else {
            add(options.min { ($0.arrives ?? .distantFuture) < ($1.arrives ?? .distantFuture) }?.id, "Arrive first")
        }
        add(options.min { $0.minutes < $1.minutes }?.id, "Shortest")
        let fewest = options.map(\.transfers).min()
        if options.contains(where: { $0.transfers != fewest }) {
            add(options.first { $0.transfers == fewest }?.id, "Fewest transfers")
        }
        let leastWalk = options.map(\.walkMinutes).min()
        if options.contains(where: { $0.walkMinutes != leastWalk }) {
            add(options.first { $0.walkMinutes == leastWalk }?.id, "Least walking")
        }
        return out
    }
}

/// Matches a stop name from Google to 511's stop list ("Mountain View Caltrain" → "Mountain View").
enum StopMatcher {
    private static let phrases = ["transit center", "light rail"]
    private static let noise: Set<String> = ["station", "caltrain", "lrt", "platform", "northbound", "southbound",
                                             "eastbound", "westbound", "and", "the", "nb", "sb", "eb", "wb"]

    /// Lowercased letters and digits, without words that differ between Google and 511.
    static func key(_ name: String) -> String {
        var n = name.lowercased().replacingOccurrences(of: "&", with: " and ")
        for phrase in phrases { n = n.replacingOccurrences(of: phrase, with: " ") }
        let words = n.split { !($0.isLetter || $0.isNumber) }.map(String.init).filter { !noise.contains($0) }
        return words.joined()
    }

    static func match(_ name: String, in stations: [Transit511.Station]) -> Transit511.Station? {
        let k = key(name)
        guard !k.isEmpty else { return nil }
        if let exact = stations.first(where: { key($0.name) == k }) { return exact }
        let close = stations.filter { s in
            let sk = key(s.name)
            return !sk.isEmpty && (sk.contains(k) || k.contains(sk))
        }
        // Prefer the closest length (the most specific match).
        return close.min { abs(key($0.name).count - k.count) < abs(key($1.name).count - k.count) }
    }

    /// Fills in missing 511 stop codes by name.
    static func resolve(_ route: TransitRoute, stations: [Transit511.Station]) -> TransitRoute {
        var r = route
        if r.fromStops.isEmpty, let s = match(r.from, in: stations) { r.fromStops = s.stopIDs }
        if r.toStops.isEmpty, let s = match(r.to, in: stations) { r.toStops = s.stopIDs }
        return r
    }
}
