import SwiftUI

// MARK: - Picking stops

/// Every stop for one agency from 511, searchable.
struct TransitStopPicker: View {
    let agency: String
    let title: String
    var selected: String = ""
    let onPick: (Transit511.Station) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var stations: [Transit511.Station] = []
    @State private var query = ""
    @State private var errorText: String?
    @State private var loading = true

    private var filtered: [Transit511.Station] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return stations }
        return stations.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List {
            if loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading stops…").foregroundStyle(Palette.muted)
                }
            }
            if let errorText {
                Text(errorText).foregroundStyle(Palette.gymText)
            }
            ForEach(filtered.prefix(300)) { station in
                Button {
                    onPick(station)
                    dismiss()
                } label: {
                    HStack {
                        Text(station.name).foregroundStyle(Palette.ink)
                        Spacer()
                        if station.name == selected {
                            Image(systemName: "checkmark").foregroundStyle(Palette.commute)
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Search stops")
        .navigationTitle(title)
        .inlineNavigationTitle()
        .task {
            do {
                stations = try await Transit511.stations(agency: agency)
            } catch {
                errorText = error.localizedDescription
            }
            loading = false
        }
    }
}

/// Agency, from and to, and a swap button. Use inside a Form in a NavigationStack.
struct TransitRouteFields: View {
    @Binding var route: TransitRoute
    var agencies: [Transit511.Agency] = Transit511.Agency.all

    var body: some View {
        Picker("Agency", selection: Binding(
            get: { route.agency },
            set: { newValue in
                if newValue != route.agency { route = TransitRoute(agency: newValue) }
            }
        )) {
            ForEach(agencies) { a in Text(a.name).tag(a.id) }
        }
        stopRow("From", name: route.from) { station in
            route.from = station.name
            route.fromStops = station.stopIDs
        }
        stopRow("To", name: route.to) { station in
            route.to = station.name
            route.toStops = station.stopIDs
        }
        Button {
            route = route.reversed
        } label: {
            Label("Swap direction", systemImage: "arrow.up.arrow.down")
        }
        .disabled(route.from.isEmpty && route.to.isEmpty)
    }

    private func stopRow(_ title: String, name: String, onPick: @escaping (Transit511.Station) -> Void) -> some View {
        NavigationLink {
            TransitStopPicker(agency: route.agency, title: title, selected: name, onPick: onPick)
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(name.isEmpty ? "Choose" : name)
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Filling timetables from the schedule

enum TransitFill {
    /// Fills each timetable's times from today's 511 schedule and sets matching steps' ride time.
    /// Returns a short summary for the user.
    @MainActor
    static func fill(_ tables: [Timetable], dayType: DayType? = nil) async -> String {
        var filled: [String] = []
        var failed: String?
        for var table in tables {
            // Routes found by name (from a route search) need 511 stop codes first.
            if let route = table.route, route.fromStops.isEmpty || route.toStops.isEmpty,
               let stations = try? await Transit511.stations(agency: route.agency) {
                let resolved = StopMatcher.resolve(route, stations: stations)
                if resolved != route {
                    table.route = resolved
                    var all = Timetables.all
                    if let i = all.firstIndex(where: { $0.id == table.id }) { all[i] = table; Timetables.save(all) }
                }
            }
            guard let route = table.liveRoute, route.isUsable else { continue }
            do {
                let trips = try await Transit511.scheduledTrips(route)
                let summary = Transit511.summary(trips)
                guard !summary.times.isEmpty else { continue }
                Timetables.setTimes(table.id, summary.times)
                if let ride = summary.rideMinutes, let dayType {
                    var steps = Routines.steps(for: dayType)
                    var changed = false
                    for i in steps.indices where steps[i].timetableID == table.id && steps[i].endTime == nil {
                        steps[i].duration = ride
                        changed = true
                    }
                    if changed { Routines.save(steps, for: dayType) }
                }
                filled.append(table.name)
            } catch {
                failed = error.localizedDescription
            }
        }
        Pref.bump()
        if let failed, filled.isEmpty { return failed }
        if filled.isEmpty { return "No scheduled times came back. Pick both stops and try again." }
        return "Filled times for " + filled.joined(separator: ", ") + " from today's schedule."
    }
}

// MARK: - Live departures

/// The next few departures between two stops, with live delays and when you'll get there.
struct LiveDeparturesCard: View {
    let route: TransitRoute
    var title: String? = nil

    @State private var trips: [Transit511.Trip] = []
    @State private var errorText: String?
    @State private var loading = false
    @State private var updated: Date?

    private var hasKey: Bool { Keychain.read(Keychain.fiveOneOne)?.isEmpty == false }

    var body: some View {
        if hasKey && route.isUsable {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel(text: "Live · " + (title ?? route.label))
                    Spacer()
                    if loading {
                        ProgressView()
                    } else {
                        Button {
                            Task { await load() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.daily(.footnote).weight(.bold))
                                .foregroundStyle(Palette.commuteText)
                                .frame(width: 32, height: 32)
                        }
                        .accessibilityLabel("Refresh live times")
                    }
                }
                if let errorText {
                    Text(errorText).font(.daily(.footnote)).foregroundStyle(Palette.gymText)
                } else if trips.isEmpty && !loading {
                    Text("Nothing leaving in the next while.")
                        .font(.daily(.footnote))
                        .foregroundStyle(Palette.muted)
                }
                ForEach(trips.prefix(4)) { trip in
                    HStack(spacing: 10) {
                        Text(trip.departs.formatted(date: .omitted, time: .shortened))
                            .font(.daily(.subheadline).weight(.heavy).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                            .frame(width: 78, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(trip.line.isEmpty ? Transit511.Agency.named(route.agency).name : trip.line)
                                .font(.daily(.footnote).weight(.bold))
                                .foregroundStyle(Palette.ink)
                            Text(arrivalText(trip))
                                .font(.daily(.caption))
                                .foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        delayTag(trip)
                    }
                }
                HStack {
                    if let updated {
                        Text("Updated " + updated.formatted(date: .omitted, time: .shortened))
                    }
                    Spacer()
                    // Required credit under the 511 SF Bay open data terms.
                    if let url = URL(string: "https://511.org") {
                        Link("Powered by 511.org", destination: url)
                            .foregroundStyle(Palette.commuteText)
                    }
                }
                .font(.daily(.caption2))
                .foregroundStyle(Palette.faint)
            }
            .card()
            .task(id: route) { await load() }
        }
    }

    private func arrivalText(_ trip: Transit511.Trip) -> String {
        if let arrives = trip.arrives, let ride = trip.rideMinutes {
            return "at " + route.to + " " + arrives.formatted(date: .omitted, time: .shortened) + " · \(ride) min"
        }
        return trip.destination.isEmpty ? route.label : "to " + trip.destination
    }

    private func delayTag(_ trip: Transit511.Trip) -> some View {
        let text: String
        let color: Color
        if let delay = trip.delayMinutes, delay >= 2 {
            text = "+\(delay) min"
            color = Palette.gymText
        } else if trip.delayMinutes != nil {
            text = "On time"
            color = Palette.foodText
        } else {
            text = "Scheduled"
            color = Palette.muted
        }
        return Text(text).font(.daily(.caption).weight(.bold)).foregroundStyle(color)
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            trips = try await Transit511.liveTrips(route)
            updated = Date()
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - Timetable live section

/// Live stops, fill-from-schedule and the return trip, for the timetable editor.
struct TimetableLiveSection: View {
    @Binding var table: Timetable
    @Binding var raw: String
    @State private var message: String?
    @State private var working = false

    private var route: Binding<TransitRoute> {
        Binding(get: { table.route ?? table.liveRoute ?? TransitRoute() },
                set: { table.route = $0 })
    }

    var body: some View {
        Section {
            if table.route == nil && table.live != .none {
                Text("Using your home station from Commute settings. Pick stops here to use any two stations, either way.")
                    .font(.daily(.footnote))
                    .foregroundStyle(Palette.muted)
            }
            TransitRouteFields(route: route)
            Button {
                Task { await fill() }
            } label: {
                HStack {
                    Label("Fill times from today's schedule", systemImage: "arrow.down.circle")
                    if working { Spacer(); ProgressView() }
                }
            }
            .disabled(working || !(table.liveRoute?.isUsable ?? false))
            Button {
                addReturn()
            } label: {
                Label("Make the return trip", systemImage: "arrow.uturn.backward")
            }
            .disabled(!(table.liveRoute?.isUsable ?? false))
            if let message {
                Text(message).font(.daily(.footnote)).foregroundStyle(Palette.muted)
            }
        } header: {
            Text("Live times")
        } footer: {
            Text("Pick the stop you leave from and the one you get off at. Daily shows only departures that stop at both, with live delays (needs a free 511 key in Commute settings). Weekday and weekend schedules differ, so fill on a day you commute.")
        }
    }

    @MainActor
    private func fill() async {
        guard let route = table.liveRoute else { return }
        working = true
        do {
            let summary = Transit511.summary(try await Transit511.scheduledTrips(route))
            if summary.times.isEmpty {
                message = "No scheduled times came back for " + route.label + "."
            } else {
                raw = Pref.joinTrains(summary.times)
                message = "\(summary.times.count) departures" + (summary.rideMinutes.map { ", about \($0) min ride" } ?? "") + "."
            }
        } catch {
            message = error.localizedDescription
        }
        working = false
    }

    private func addReturn() {
        guard let route = table.liveRoute else { return }
        let back = Timetable(id: UUID().uuidString, name: Transit511.Agency.named(route.agency).name + ": " + route.reversed.label,
                             route: route.reversed)
        Timetables.save(Timetables.all + [back])
        Pref.bump()
        message = "Added \"\(back.name)\" to your timetables."
    }
}

// MARK: - Trip builder

/// Build a trip from legs (e.g. Caltrain to Mountain View, then VTA to the office) and add it to a routine.
struct TripBuilderView: View {
    let type: DayType
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage(Pref.liveStationName) private var homeStation = ""
    @State private var direction: TripDirection = .arriveBy
    @State private var legs: [TripLeg] = []
    @State private var addReturn = true
    @State private var started = false

    var body: some View {
        Form {
            Section {
                PillSegment(TripDirection.allCases, selection: $direction) { $0.title }
                    .onChange(of: direction) { _, _ in
                        // Switching between "to work" and "home" flips the legs.
                        if !legs.isEmpty { legs = TripPlanner.returnTrip(legs) }
                    }
            } footer: {
                Text(direction == .arriveBy
                     ? "Each leg is the latest one that still makes the next, so you get to work on time."
                     : "Each leg is the next one you can catch after the one before, starting when work ends.")
            }

            Section {
                ForEach($legs) { $leg in
                    NavigationLink {
                        LegEditorView(leg: $leg)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: leg.kind.symbol)
                                .foregroundStyle(Palette.commute)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(leg.title).font(.daily(.body).weight(.semibold))
                                Text(legSummary(leg))
                                    .font(.daily(.caption))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
                .onDelete { legs.remove(atOffsets: $0) }
                .onMove { legs.move(fromOffsets: $0, toOffset: $1) }
                Button {
                    let last = legs.last
                    legs.append(TripLeg(kind: .walk, from: last?.to ?? "", minutes: 5, transfer: 0))
                } label: {
                    Label("Add a leg", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Legs, in order")
            } footer: {
                Text("Tap a leg to set its stops and times. With a 511 key, train and light-rail legs get live times and today's schedule.")
            }

            Section {
                Toggle("Also add the way back", isOn: $addReturn)
            } footer: {
                Text("Adds the same legs in reverse after work, catching the next one at each stop.")
            }
        }
        .navigationTitle("Plan a trip")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") { save() }
                    .disabled(legs.isEmpty)
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            let home = homeStation.isEmpty ? "San Francisco" : homeStation
            legs = TripPlanner.template(.arriveBy, home: home, station: "Mountain View", office: "")
            // Reuse the Caltrain stops already picked in Commute settings.
            let d = UserDefaults.standard
            let homeStops = (d.string(forKey: Pref.liveHomeStops) ?? "").split(separator: ",").map(String.init)
            let mvStops = (d.string(forKey: Pref.liveMountainViewStops) ?? "").split(separator: ",").map(String.init)
            if !homeStation.isEmpty, legs.first?.route?.isCaltrain == true {
                legs[0].route?.fromStops = homeStops
                legs[0].route?.toStops = mvStops
            }
        }
    }

    private func legSummary(_ leg: TripLeg) -> String {
        var parts = ["\(leg.minutes) min"]
        if leg.transfer > 0 { parts.append("\(leg.transfer) min to the stop") }
        if let route = leg.route, route.isUsable { parts.append("live") }
        return parts.joined(separator: " · ")
    }

    private func save() {
        TripSaver.add(legs, direction: direction, to: type, addReturn: addReturn)
        onSaved()
        dismiss()
    }
}

/// Adds a trip (and optionally the way back) to a routine, then fills its timetables in the background.
enum TripSaver {
    static func anchor(_ direction: TripDirection) -> Int {
        switch direction {
        case .arriveBy: return MySchedule.workStart.totalMinutes
        case .leaveAfter: return CommuteTimes.workEnd
        }
    }

    @MainActor
    static func add(_ legs: [TripLeg], direction: TripDirection, to type: DayType, addReturn: Bool,
                    replacing: Bool = false) {
        var steps = Routines.steps(for: type)
        var tables = Timetables.all
        if replacing {
            // Swap out the old way there/back: drop the travel steps on that side of Work.
            steps = TripPlanner.removingTravel(from: steps, direction: direction)
            if addReturn {
                steps = TripPlanner.removingTravel(from: steps, direction: direction == .arriveBy ? .leaveAfter : .arriveBy)
            }
        }

        let there = TripPlanner.build(legs, direction: direction, anchor: anchor(direction))
        steps.insert(contentsOf: there.steps, at: TripPlanner.insertionIndex(in: steps, direction: direction))
        tables += there.timetables
        var newTables = there.timetables

        if addReturn {
            let backDirection: TripDirection = direction == .arriveBy ? .leaveAfter : .arriveBy
            let back = TripPlanner.build(TripPlanner.returnTrip(legs), direction: backDirection, anchor: anchor(backDirection))
            steps.insert(contentsOf: back.steps, at: TripPlanner.insertionIndex(in: steps, direction: backDirection))
            tables += back.timetables
            newTables += back.timetables
        }

        Timetables.save(tables)
        Routines.save(steps, for: type)
        Pref.bump()
        Task { _ = await TransitFill.fill(newTables, dayType: type) }
    }
}

/// One leg: how you travel, between which stops, and how long it takes.
struct LegEditorView: View {
    @Binding var leg: TripLeg

    private let kinds: [StepKind] = [.caltrain, .vta, .bus, .shuttle, .walk, .bike, .drive]

    private var defaultAgency: String {
        switch leg.kind {
        case .caltrain: return Transit511.Agency.caltrain.id
        case .vta: return Transit511.Agency.vta.id
        default: return Transit511.Agency.vta.id
        }
    }

    var body: some View {
        Form {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(kinds) { kind in
                            ChoiceChip(title: kind == .caltrain ? "Train" : kind == .vta ? "Light rail" : kind.title,
                                       symbol: kind.symbol, isOn: leg.kind == kind, tint: Palette.commute) {
                                leg.kind = kind
                                if !leg.usesTimetable { leg.route = nil }
                                else if let route = leg.route, route.agency != defaultAgency, kind != .bus {
                                    leg.route = TransitRoute(agency: defaultAgency, from: route.from, to: route.to)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("How")
            }

            if leg.usesTimetable && leg.kind != .shuttle {
                Section {
                    Toggle("Live times from 511", isOn: Binding(
                        get: { leg.route != nil },
                        set: { on in
                            leg.route = on ? TransitRoute(agency: defaultAgency, from: leg.from, to: leg.to) : nil
                        }
                    ))
                    if leg.route != nil {
                        TransitRouteFields(route: Binding(
                            get: { leg.route ?? TransitRoute(agency: defaultAgency) },
                            set: { newValue in
                                leg.route = newValue
                                leg.from = newValue.from
                                leg.to = newValue.to
                            }
                        ))
                    }
                } footer: {
                    Text("Pick the stops so Daily can show live departures and fill the schedule. Without them, enter the departure times yourself later in Timetables.")
                }
            }

            if leg.route == nil {
                Section("Where") {
                    TextField("From", text: $leg.from)
                    TextField("To", text: $leg.to)
                }
            }

            Section {
                MinutesStepper(title: "Ride", minutes: $leg.minutes, range: 1...180, step: 1)
                MinutesStepper(title: "Time to get to the stop", minutes: $leg.transfer, range: 0...60, step: 1)
            } header: {
                Text("Times")
            } footer: {
                Text("\"Time to get to the stop\" is your walk before this leg, or the time to change from the last one. The ride time is updated from the schedule when you add the trip.")
            }
        }
        .navigationTitle(leg.title)
        .inlineNavigationTitle()
    }
}
