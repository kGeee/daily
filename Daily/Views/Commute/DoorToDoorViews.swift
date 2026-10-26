import SwiftUI
import MapKit

// MARK: - Address search (Apple Maps, no key)

@MainActor
final class AddressCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        // No location permission: bias toward the Bay Area.
        completer.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 37.55, longitude: -122.15),
                                              span: MKCoordinateSpan(latitudeDelta: 1.6, longitudeDelta: 1.6))
    }

    func update(_ query: String) {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            results = []
        } else {
            completer.queryFragment = query
        }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        Task { @MainActor in self.results = completer.results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
}

/// Type an address or place; picks it with coordinates from Apple Maps.
struct AddressSearchView: View {
    let title: String
    let onPick: (SavedPlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var completer = AddressCompleter()
    @State private var query = ""
    @State private var resolving = false

    var body: some View {
        List {
            Section {
                TextField("Address or place", text: $query)
                    .noAutocapitalization()
                    .autocorrectionDisabled()
                    .onChange(of: query) { _, newValue in completer.update(newValue) }
            }
            if resolving {
                HStack(spacing: 10) { ProgressView(); Text("Finding it…").foregroundStyle(Palette.muted) }
            }
            Section {
                ForEach(Array(completer.results.enumerated()), id: \.offset) { _, result in
                    Button {
                        Task { await pick(result) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.title).foregroundStyle(Palette.ink)
                            if !result.subtitle.isEmpty {
                                Text(result.subtitle).font(.daily(.caption)).foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Use \"\(query)\" as typed") {
                        onPick(SavedPlace(address: query.trimmingCharacters(in: .whitespaces)))
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(title)
        .inlineNavigationTitle()
    }

    private func pick(_ completion: MKLocalSearchCompletion) async {
        resolving = true
        defer { resolving = false }
        let address = [completion.title, completion.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
        var place = SavedPlace(address: address)
        if let item = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start().mapItems.first {
            place.latitude = item.placemark.coordinate.latitude
            place.longitude = item.placemark.coordinate.longitude
            if let name = item.name, completion.subtitle.isEmpty == false, name != completion.title {
                place.title = name
            }
        }
        onPick(place)
        dismiss()
    }
}

// MARK: - Door-to-door planner

/// Home and work addresses → the best transit routes each way (walk, bus, light rail, train), which
/// you can add to a routine.
struct CommutePlannerView: View {
    /// The kind of day to add routes to by default (when opened from a routine).
    var type: DayType? = nil

    @State private var home = SavedPlaces.home
    @State private var work = SavedPlaces.work
    @State private var arriveBy = MySchedule.workStart.totalMinutes
    @State private var leaveAt = CommuteTimes.workEnd
    @State private var preference: TransitDirections.Preference = .best
    @State private var modes: Set<String> = Set(CommutePlannerView.allModes.map(\.id))
    @State private var there: [TransitOption] = []
    @State private var back: [TransitOption] = []
    @State private var loading = false
    @State private var errorText: String?

    struct Mode: Identifiable { let id: String; let title: String; let symbol: String; let google: [String] }
    static let allModes = [
        Mode(id: "bus", title: "Bus", symbol: "bus.fill", google: ["BUS"]),
        Mode(id: "train", title: "Train", symbol: "tram.fill", google: ["TRAIN", "RAIL"]),
        Mode(id: "light", title: "Light rail", symbol: "lightrail.fill", google: ["LIGHT_RAIL"]),
        Mode(id: "subway", title: "BART / subway", symbol: "train.side.front.car", google: ["SUBWAY"])
    ]

    private var hasKey: Bool { Keychain.read(PlaceSearch.googleAccount)?.isEmpty == false }
    private var googleModes: [String] {
        modes.count == Self.allModes.count ? [] : Self.allModes.filter { modes.contains($0.id) }.flatMap(\.google)
    }
    private var arriveDate: Date { CommuteTimes.nextCommute(at: arriveBy) }
    private var leaveDate: Date { CommuteTimes.nextCommute(at: leaveAt) }

    var body: some View {
        Form {
            Section {
                placeRow("Home", symbol: "house.fill", place: home) { place in
                    home = place
                    SavedPlaces.set(place, SavedPlaces.homeKey)
                    Pref.bump()
                }
                placeRow("Work", symbol: "briefcase.fill", place: work) { place in
                    work = place
                    SavedPlaces.set(place, SavedPlaces.workKey)
                    Pref.bump()
                }
            } footer: {
                Text("Addresses stay on this device. They're sent to Google only when you search for routes.")
            }

            Section("When") {
                TimeField(title: "Be at work by", minutes: $arriveBy)
                TimeField(title: "Leave work at", minutes: $leaveAt)
            }

            Section {
                PillSegment(TransitDirections.Preference.allCases, selection: $preference) { $0.title }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.allModes) { mode in
                            ChoiceChip(title: mode.title, symbol: mode.symbol, isOn: modes.contains(mode.id),
                                       tint: Palette.commute) {
                                if modes.contains(mode.id) {
                                    if modes.count > 1 { modes.remove(mode.id) }
                                } else {
                                    modes.insert(mode.id)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Routes")
            } footer: {
                Text("Walking to and between stops is always included.")
            }

            if hasKey {
                Section {
                    Button {
                        Task { await search() }
                    } label: {
                        HStack {
                            Label("Find routes", systemImage: "magnifyingglass")
                            if loading { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(loading || !home.isSet || !work.isSet)
                    if let errorText {
                        Text(errorText).font(.daily(.footnote)).foregroundStyle(Palette.gymText)
                    }
                }
            } else {
                Section {
                    NavigationLink("Add a Google key") { MapsSettingsPage() }
                    if let url = appleMapsURL {
                        Link("Open directions in Apple Maps", destination: url)
                    }
                } footer: {
                    Text("Door-to-door transit routes come from Google's Routes API with your own key (Settings → Maps & ratings; turn on the Routes API for it in Google Cloud). Google bills past its free monthly usage. Apple Maps shows the same trip without a key, but can't hand the route back to Daily.")
                }
            }

            if !there.isEmpty {
                optionsSection("To work · by " + arriveDate.formatted(.dateTime.weekday(.abbreviated).hour().minute()),
                               options: there, direction: .arriveBy, destination: work.label)
            }
            if !back.isEmpty {
                optionsSection("Home · from " + leaveDate.formatted(.dateTime.weekday(.abbreviated).hour().minute()),
                               options: back, direction: .leaveAfter, destination: home.label)
            }
        }
        .navigationTitle("Home ⇄ work")
        .inlineNavigationTitle()
    }

    private var appleMapsURL: URL? {
        guard home.isSet, work.isSet else { return nil }
        var c = URLComponents(string: "https://maps.apple.com/")
        c?.queryItems = [URLQueryItem(name: "saddr", value: home.address),
                         URLQueryItem(name: "daddr", value: work.address),
                         URLQueryItem(name: "dirflg", value: "r")]
        return c?.url
    }

    private func placeRow(_ title: String, symbol: String, place: SavedPlace,
                          onPick: @escaping (SavedPlace) -> Void) -> some View {
        NavigationLink {
            AddressSearchView(title: title, onPick: onPick)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(Palette.commute)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.daily(.body).weight(.semibold))
                    Text(place.isSet ? place.label : "Add an address")
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                }
            }
        }
    }

    private func optionsSection(_ title: String, options: [TransitOption], direction: TripDirection,
                                destination: String) -> some View {
        let badges = TransitOption.badges(options, arriveBy: direction == .arriveBy)
        return Section(title) {
            ForEach(options) { option in
                NavigationLink {
                    RouteDetailView(option: option, direction: direction, destination: destination, initialType: type)
                } label: {
                    RouteOptionRow(option: option, badges: badges[option.id] ?? [])
                }
            }
        }
    }

    @MainActor
    private func search() async {
        loading = true
        errorText = nil
        defer { loading = false }
        let from = home, to = work, arrive = arriveDate, leave = leaveDate, pref = preference, m = googleModes
        do {
            async let a = TransitDirections.routes(from: from, to: to, when: .arriveBy(arrive), preference: pref, modes: m)
            async let b = TransitDirections.routes(from: to, to: from, when: .departAt(leave), preference: pref, modes: m)
            there = try await a
            back = try await b
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// "7:52 – 8:55 · 63 min" with the legs as a row of icons.
struct RouteOptionRow: View {
    let option: TransitOption
    var badges: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(timeText)
                    .font(.daily(.subheadline).weight(.heavy).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("\(option.minutes) min")
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.commuteText)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(option.legs.enumerated()), id: \.offset) { i, leg in
                        if i > 0 {
                            Image(systemName: "chevron.right").font(.daily(.caption2)).foregroundStyle(Palette.faint)
                        }
                        HStack(spacing: 3) {
                            Image(systemName: leg.isWalk ? "figure.walk" : leg.kind.symbol)
                            Text(leg.isWalk ? "\(leg.minutes)" : (leg.line.isEmpty ? leg.agency : leg.line))
                                .lineLimit(1)
                        }
                        .font(.daily(.caption).weight(.semibold))
                        .foregroundStyle(leg.isWalk ? Palette.muted : Palette.commuteText)
                        .padding(.horizontal, leg.isWalk ? 2 : 7)
                        .frame(height: 24)
                        .background(leg.isWalk ? Color.clear : Palette.commuteTint, in: Capsule())
                    }
                }
            }
            HStack(spacing: 6) {
                Text(summary).font(.daily(.caption)).foregroundStyle(Palette.muted)
                ForEach(badges, id: \.self) { badge in
                    Text(badge)
                        .font(.daily(.caption2).weight(.bold))
                        .foregroundStyle(Palette.foodText)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(Palette.foodTint, in: Capsule())
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var timeText: String {
        guard let leaves = option.leaves, let arrives = option.arrives else { return "Times vary" }
        return leaves.formatted(date: .omitted, time: .shortened) + " – " + arrives.formatted(date: .omitted, time: .shortened)
    }

    private var summary: String {
        let transfers = option.transfers == 0 ? "No transfers" : option.transfers == 1 ? "1 transfer" : "\(option.transfers) transfers"
        return transfers + " · \(option.walkMinutes) min walking"
    }
}

/// Every leg of a route, and adding it to a routine.
struct RouteDetailView: View {
    let option: TransitOption
    let direction: TripDirection
    let destination: String
    var initialType: DayType? = nil

    @State private var dayType: DayType = DayType.allCases.first ?? .shuttle
    @State private var addReturn = false
    @State private var replace = true
    @State private var added = false

    var body: some View {
        Form {
            Section {
                RouteOptionRow(option: option)
            }
            Section("Step by step") {
                ForEach(Array(option.legs.enumerated()), id: \.offset) { _, leg in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: leg.isWalk ? "figure.walk" : leg.kind.symbol)
                            .foregroundStyle(leg.isWalk ? Palette.muted : Palette.commute)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(leg.title).font(.daily(.body).weight(.semibold))
                            if !leg.isWalk {
                                Text(leg.from + " → " + leg.to)
                                    .font(.daily(.caption))
                                    .foregroundStyle(Palette.muted)
                                Text(legDetail(leg))
                                    .font(.daily(.caption))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                        Spacer()
                        if let departs = leg.departs {
                            Text(departs.formatted(date: .omitted, time: .shortened))
                                .font(.daily(.subheadline).weight(.bold).monospacedDigit())
                                .foregroundStyle(Palette.ink)
                        }
                    }
                }
            }
            Section {
                Picker("Kind of day", selection: $dayType) {
                    ForEach(DayType.allCases) { t in Text(t.title).tag(t) }
                }
                Toggle(direction == .arriveBy ? "Replace my current way to work" : "Replace my current way home",
                       isOn: $replace)
                Toggle("Also add the same route back", isOn: $addReturn)
                Button {
                    TripSaver.add(option.tripLegs(destination: destination), direction: direction, to: dayType,
                                  addReturn: addReturn, replacing: replace)
                    added = true
                } label: {
                    Label(added ? "Added" : "Add to " + dayType.title, systemImage: added ? "checkmark.circle.fill" : "plus.circle.fill")
                }
                .disabled(added)
            } header: {
                Text("Use this route")
            } footer: {
                Text(direction == .arriveBy
                     ? "Daily picks the latest bus and train each day that still gets you there on time, with live times where 511 covers the line."
                     : "Daily picks the next bus and train you can catch after work, with live times where 511 covers the line.")
            }
        }
        .navigationTitle(direction == .arriveBy ? "To work" : "Home")
        .inlineNavigationTitle()
        .onChange(of: dayType) { _, _ in added = false }
        .onAppear { if let initialType, !added { dayType = initialType } }
    }

    private func legDetail(_ leg: TransitOption.Leg) -> String {
        var parts = ["\(leg.minutes) min"]
        if leg.stopCount > 0 { parts.append(leg.stopCount == 1 ? "1 stop" : "\(leg.stopCount) stops") }
        if !leg.headsign.isEmpty { parts.append("toward " + leg.headsign) }
        return parts.joined(separator: " · ")
    }
}
