#if os(iOS)
import SwiftUI
import SwiftData

/// Your next ride: when to leave, the trip, other ways to go, and the week.
struct OneCommutePage: View {
    @Environment(\.modelContext) private var context
    @Environment(OneShell.self) private var shell: OneShell?
    @AppStorage(OneThing.commuteKey) private var showCommute = true
    @AppStorage("nowLiveActivity", store: SharedStore.defaults) private var onLockScreen = true
    @State private var toast: OneToast?

    /// The next trip and the day it's on.
    private struct Ride {
        var day: Date
        var typeID: String
        var steps: [RoutineStep]
        var overrides: [String: StepOverride]
        var trip: OneCommute.Trip
        /// Minutes since that day began; negative before it.
        var minute: Int
        var isToday: Bool { minute >= 0 }
    }

    var body: some View {
        OneScope { data in page(data, mix: DayMix.load()) }
            .oneToast($toast)
    }

    @ViewBuilder
    private func page(_ data: OneData, mix: OneWeekMix) -> some View {
        let ride = nextRide(data, mix: mix)
        if ride == nil, !mix.hasTrips {
            empty
        } else {
            OnePage(OneCommute.title(for: ride?.trip.way), fill: Palette.spotRide) {
                if let ride {
                    when(ride)
                    OneTripLine(trip: ride.trip, day: ride.day)
                    meal(ride, data)
                    others(ride, data, mix: mix)
                } else {
                    OneTitle("Nothing coming up")
                    OneNote("There’s no trip in the next seven days.")
                }
                switches
                OneTitle("This week")
                OneCard { OneTravelGrid(mix: mix, today: weekday(data.now), toast: $toast) }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { gear } }
        }
    }

    private var empty: some View {
        OnePage("Commute", fill: Palette.spotRide) {
            Text("No commute yet")
                .font(.daily(size: 46, weight: .bold))
                .tracking(-1.6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            OneNote("Tell Daily how you get to work, and it says when to leave, there and back.")
        } action: {
            NavigationLink("Set up how you travel") { OneCommuteSettingsPage() }
                .buttonStyle(SpotButtonStyle())
        }
    }

    private var gear: some View {
        NavigationLink {
            OneCommuteSettingsPage()
        } label: {
            Image(systemName: "gearshape")
                .font(.daily(size: 17, weight: .semibold))
                .foregroundStyle(Palette.heroOn)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .accessibilityLabel("Commute settings")
    }

    // MARK: Finding the ride

    private func nextRide(_ data: OneData, mix: OneWeekMix) -> Ride? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: data.now)
        // By the clock, so a day when the clocks change isn't an hour off.
        let clock = cal.dateComponents([.hour, .minute], from: data.now)
        let nowMinute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let type = data.planner.type(for: day) else { continue }
            let steps = mix.routines[type.rawValue] ?? []
            let overrides = Routines.overrides(for: DayKey.of(day))
            let minute = nowMinute - offset * 1440
            let done = Set(steps.map(\.id).filter { data.isChecked($0, on: day) })
            let trips = OneCommute.trips(for: steps, overrides: overrides, timesFor: mix.times)
            if let trip = OneCommute.current(in: trips, at: minute, done: done) {
                return Ride(day: day, typeID: type.rawValue, steps: steps, overrides: overrides, trip: trip, minute: minute)
            }
        }
        return nil
    }

    private func weekday(_ date: Date) -> Int {
        DayPlanner.patternIndex(forWeekday: Calendar.current.component(.weekday, from: date))
    }

    // MARK: When to leave

    private func when(_ ride: Ride) -> some View {
        let big = countdown(ride)
        return VStack(alignment: .leading, spacing: 0) {
            Text(big.label).font(.daily(size: 19, weight: .bold))
            Text(big.value)
                .font(.daily(size: 68, weight: .bold))
                .tracking(-2)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let main = ride.trip.main {
                OneRideStatus(sentence: sentence(main, ride), route: route(main),
                              departs: ride.isToday ? OneCommute.date(main.start, on: ride.day) : nil)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func countdown(_ ride: Ride) -> (label: String, value: String) {
        switch OneCommute.countdown(to: ride.trip, at: ride.minute) {
        case .leaveBy(let minute): return ("Leave by", OneTripLine.time(minute))
        case .leaveIn(let minutes): return ("Leave in", "\(minutes) min")
        case .leaveNow: return ("Time to go", "Leave now")
        case .onTheWay(let there):
            let arrives = there.map { OneTripLine.time($0) }
            return (arrives == nil ? "You’re on your way" : "You’re on your way, there by", arrives ?? ride.trip.to)
        }
    }

    /// "Caltrain home at 6:52 PM", with the day when it isn't today.
    private func sentence(_ main: OneCommute.Trip.Leg, _ ride: Ride) -> String {
        var text = main.title
        if main.isScheduled { text += (main.isEstimate ? " at about " : " at ") + OneTripLine.time(main.start) }
        if ride.minute < 0 {
            text += ride.minute >= -1440 ? " tomorrow" : " on " + ride.day.formatted(.dateTime.weekday(.wide))
        }
        return text
    }

    private func route(_ main: OneCommute.Trip.Leg) -> TransitRoute? {
        main.timetableID.flatMap { Timetables.get($0)?.liveRoute }
    }

    // MARK: Food at the other end

    @ViewBuilder
    private func meal(_ ride: Ride, _ data: OneData) -> some View {
        if ride.trip.way == .home, let arrives = ride.trip.arrives, let meal = nextMeal(ride, data) {
            let after = Int(meal.start.timeIntervalSince(OneCommute.date(arrives, on: ride.day)) / 60)
            Button { shell?.tab = .food } label: {
                OneCard {
                    OneRow(meal.title + " at " + meal.start.formatted(date: .omitted, time: .shortened),
                           detail: OneCommute.mealNote(minutesAfter: after)) {
                        Image(systemName: "fork.knife").font(.daily(size: 17, weight: .semibold)).frame(width: 26)
                    } trail: {
                        OneChevron()
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Food")
        }
    }

    private func nextMeal(_ ride: Ride, _ data: OneData) -> OneThing.Item? {
        let leave = OneCommute.date(ride.trip.leaveBy, on: ride.day)
        return data.items(on: ride.day).first {
            $0.kind == .meal && !$0.done && $0.start >= leave && OneThing.mealSlot(of: $0.id) != .snack
        }
    }

    // MARK: Another way

    @ViewBuilder
    private func others(_ ride: Ride, _ data: OneData, mix: OneWeekMix) -> some View {
        let choices = OneCommute.choices(for: ride.trip.way, steps: ride.steps, overrides: ride.overrides, mix: mix)
        if choices.count > 1, ride.minute < (ride.trip.legs.first?.start ?? 0) {
            OneTitle(ride.trip.way == .home ? "Go home another way" : "Go another way")
            OneCard {
                ForEach(choices) { choice in
                    if choice.id != choices.first?.id { OneDivider() }
                    choiceRow(choice, ride, data, mix: mix)
                }
            }
        }
    }

    private func choiceRow(_ choice: OneCommute.Choice, _ ride: Ride, _ data: OneData, mix: OneWeekMix) -> some View {
        let gone = !choice.isOn && choice.leaveBy < ride.minute
        return Button { choose(choice, ride, data, mix: mix) } label: {
            OneRow(name(choice), detail: gone ? "Already left" : detail(choice, home: ride.trip.way == .home)) {
                Image(systemName: choice.symbol).font(.daily(size: 18, weight: .semibold)).frame(width: 26)
            } trail: {
                if !gone { OneCheck(on: choice.isOn) }
            }
        }
        .buttonStyle(.plain)
        .disabled(gone)
        .opacity(gone ? 0.55 : 1)
        .accessibilityAddTraits(choice.isOn ? .isSelected : [])
    }

    private func name(_ choice: OneCommute.Choice) -> String {
        guard let departs = choice.departs else { return choice.name }
        return choice.name + (choice.isEstimate ? " at about " : " at ") + OneTripLine.time(departs)
    }

    private func detail(_ choice: OneCommute.Choice, home: Bool) -> String {
        let leave = "Leave by " + OneTripLine.time(choice.leaveBy)
        guard let arrives = choice.arrives else { return leave }
        return leave + (home ? ", home by " : ", there by ") + OneTripLine.time(arrives)
    }

    /// Changes this one day; the usual week stays.
    private func choose(_ choice: OneCommute.Choice, _ ride: Ride, _ data: OneData, mix: OneWeekMix) {
        guard !choice.isOn else { return }
        let key = DayKey.of(ride.day)
        let when = ride.isToday ? " today" : " that day"
        switch choice.change {
        case .time(let step, let minutes):
            let before = ride.overrides[step]
            Routines.setOverride(StepOverride(time: minutes), step: step, dayKey: key)
            Pref.bump()
            toast = OneToast(name(choice) + when) {
                Routines.setOverride(before, step: step, dayKey: key)
                Pref.bump()
            }
        case .mode(let mode):
            guard let travel = mix.travel(in: ride.steps) else { return }
            let out = ride.trip.way == .toWork ? mode : travel.out
            let back = ride.trip.way == .toWork ? travel.back : mode
            var id = ride.typeID
            let undoType = DayMix.undoable { id = DayMix.dayType(out: out, back: back, from: ride.typeID) }
            // A time picked for the old ride doesn't fit the new one.
            let legs = ride.trip.legs.map(\.id)
            for leg in legs { Routines.setOverride(nil, step: leg, dayKey: key) }
            let undoDay = setDay(key, to: id, data)
            Pref.bump()
            toast = OneToast(name(choice) + when) {
                undoDay()
                for leg in legs { Routines.setOverride(ride.overrides[leg], step: leg, dayKey: key) }
                undoType()
            }
        }
    }

    private func setDay(_ key: String, to id: String, _ data: OneData) -> () -> Void {
        if let row = data.planner.overrides.first(where: { $0.dayKey == key }) {
            let before = row.typeRaw
            row.typeRaw = id
            try? context.save()
            return {
                // It may have been removed since, as a duplicate.
                guard !row.isDeleted, row.modelContext != nil else { return }
                row.typeRaw = before
                try? context.save()
            }
        }
        let row = DayTypeOverride(dayKey: key, typeRaw: id)
        context.insert(row)
        // Saved right away: `DayMix` looks here before it drops kinds of day nothing uses.
        try? context.save()
        return {
            guard !row.isDeleted, row.modelContext != nil else { return }
            context.delete(row)
            try? context.save()
        }
    }

    // MARK: Switches

    private var switches: some View {
        VStack(spacing: 10) {
            OneCard {
                OneSwitch("Lock Screen countdown", symbol: "lock", isOn: Binding(
                    get: { onLockScreen },
                    set: { on in
                        onLockScreen = on
                        if on, !WidgetSync.canShowLiveActivities {
                            toast = OneToast("Turn on Live Activities for Daily in the Settings app")
                        }
                        Task { await NowActivity.sync() }
                    }
                ))
            }
            OneCard { OneSwitch("Show commute in Daily", symbol: "tram", isOn: $showCommute) }
        }
    }
}

// MARK: - The trip as a line

/// Leave, ride, arrive, with the minutes between. Trips with changes become a short list.
struct OneTripLine: View {
    let trip: OneCommute.Trip
    let day: Date

    static func time(_ minutes: Int) -> String { ClockTime(minutes: minutes).label }

    var body: some View {
        if trip.legs.count == 1, let leg = trip.legs.first {
            ViewThatFits(in: .horizontal) {
                line(leg)
                list
            }
            .padding(.vertical, 6)
        } else {
            list.padding(.vertical, 6)
        }
    }

    private func line(_ leg: OneCommute.Trip.Leg) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if leg.walk > 0 {
                stop(leg.start - leg.walk, trip.from)
                stretch(leg.walk, symbol: "figure.walk", solid: false)
                stop(leg.start, leg.kind == .caltrain || leg.kind == .vta ? "Station" : (leg.isScheduled ? "Stop" : "Start"))
            } else {
                stop(leg.start, trip.from)
            }
            if let arrives = trip.arrives {
                stretch(max(arrives - leg.start, 0), symbol: leg.kind.symbol, solid: true)
                stop(arrives, trip.to)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func stop(_ minutes: Int, _ name: String) -> some View {
        VStack(spacing: 2) {
            Text(Self.time(minutes)).font(.daily(size: 17, weight: .bold)).lineLimit(1)
            Text(name).font(.daily(size: 14)).opacity(0.9).lineLimit(1)
        }
        .fixedSize()
    }

    private func stretch(_ minutes: Int, symbol: String, solid: Bool) -> some View {
        VStack(spacing: 4) {
            OneTripDash()
                .stroke(Palette.heroOn.opacity(solid ? 1 : 0.6),
                        style: StrokeStyle(lineWidth: solid ? 5 : 3, dash: solid ? [] : [3, 3]))
                .frame(height: 20)
            Image(systemName: symbol).font(.daily(size: 15, weight: .semibold))
            Text("\(minutes) min").font(.daily(size: 13, weight: .bold)).lineLimit(1).fixedSize()
        }
        .frame(minWidth: 48, idealWidth: 48, maxWidth: .infinity)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(trip.legs, id: \.id) { leg in
                OneRow(leg.title, detail: legDetail(leg)) {
                    Image(systemName: leg.kind.symbol).font(.daily(size: 17, weight: .semibold)).frame(width: 26)
                } trail: {
                    Text(Self.time(leg.start)).font(.daily(size: 17, weight: .bold)).lineLimit(1)
                }
            }
            if let arrives = trip.arrives {
                OneRow(trip.to) {
                    Image(systemName: "mappin").font(.daily(size: 17, weight: .semibold)).frame(width: 26)
                } trail: {
                    Text(Self.time(arrives)).font(.daily(size: 17, weight: .bold)).lineLimit(1)
                }
            }
        }
    }

    private func legDetail(_ leg: OneCommute.Trip.Leg) -> String? {
        var parts: [String] = []
        if leg.walk > 0 { parts.append("\(leg.walk) min to get there") }
        if let end = leg.end { parts.append("\(max(end - leg.start, 0)) min ride") }
        if leg.isScheduled { return parts.isEmpty ? nil : parts.joined(separator: ", ") }
        return leg.end.map { "\(max($0 - leg.start, 0)) min" }
    }
}

private struct OneTripDash: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

// MARK: - Live times

/// The sentence under the big time. It says "on time" or how late only when 511 answers for that departure.
private struct OneRideStatus: View {
    let sentence: String
    let route: TransitRoute?
    let departs: Date?
    @State private var delay: Int?

    private var key: String { sentence + (route?.label ?? "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(sentence + OneCommute.status(delay: delay))
                .font(.daily(size: 19))
                .fixedSize(horizontal: false, vertical: true)
            // Required credit under the 511 SF Bay open data terms.
            if delay != nil, let url = URL(string: "https://511.org") {
                Link(destination: url) {
                    Text("Powered by 511.org").font(.daily(size: 13)).underline().frame(minHeight: 32)
                }
                .foregroundStyle(Palette.heroOn.opacity(0.85))
            }
        }
        .task(id: key) { await watch() }
    }

    private func watch() async {
        delay = nil
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: .seconds(180))
        }
    }

    private func load() async {
        guard let route, route.isUsable, let departs, Keychain.read(Keychain.fiveOneOne)?.isEmpty == false else { return }
        let away = departs.timeIntervalSinceNow
        // Live times only reach about an hour and a half ahead.
        guard away > -600, away < 5400 else { return }
        guard let trips = try? await Transit511.liveTrips(route), !Task.isCancelled else { return }
        delay = trips.first { abs($0.scheduled.timeIntervalSince(departs)) < 90 }?.delayMinutes
    }
}
#endif
