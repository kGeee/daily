import Foundation
import SwiftData

/// Your week without kinds of day: which days you train, and how you travel there and back. The app still
/// keeps kinds of day underneath; this finds or makes the one that fits, so nobody has to pick a "gym day".
///
/// Weekdays count like `DayPlanner.pattern`: 0 is Monday, 6 is Sunday. The rules are in `OneWeekMix`; this
/// loads and saves it. Kinds of day and routines always live in the standard defaults.
enum DayMix {
    static let modesKey = "pref.travelModes"
    static let backsKey = "pref.travelBacks"
    private static let patternKey = "weekPattern"
    /// Minutes for ways of travelling that have no older setting.
    private static func minutesKey(_ mode: CommuteMode) -> String { "pref.travelMinutes." + mode.rawValue }
    private static let busWalkKey = "pref.travelWalk.bus"
    /// Everything kept in minutes, for backups.
    static var minuteKeys: [String] { CommuteMode.allCases.map { minutesKey($0) } + [busWalkKey] }

    /// When training starts on a weekday, or nil for a rest day.
    static func training(on weekday: Int, defaults: UserDefaults = .standard) -> ClockTime? {
        load(defaults: defaults).training(on: weekday).map { ClockTime(minutes: $0) }
    }

    /// Turns training on (at a time) or off for a weekday, keeping that day's travel.
    static func setTraining(_ time: ClockTime?, on weekday: Int, defaults: UserDefaults = .standard) {
        change(defaults) { $0.setTraining(time?.totalMinutes, on: weekday) }
    }

    /// How you get to work and back on a weekday. Nil is a day with no commute; `.remote` is working from home.
    static func travel(on weekday: Int, defaults: UserDefaults = .standard) -> (out: CommuteMode, back: CommuteMode)? {
        load(defaults: defaults).travel(on: weekday)
    }

    /// Changes one side of a weekday's travel, keeping its training.
    static func setTravel(out: CommuteMode, back: CommuteMode, on weekday: Int, defaults: UserDefaults = .standard) {
        change(defaults) { $0.setTravel(out: out, back: back, on: weekday) }
    }

    /// No work that weekday. Training stays.
    static func setOff(on weekday: Int, defaults: UserDefaults = .standard) {
        change(defaults) { $0.setOff(on: weekday) }
    }

    /// The ways of travelling you've turned on.
    static func modes(defaults: UserDefaults = .standard) -> [CommuteMode] { load(defaults: defaults).modes }

    /// Turns a way of travelling on or off. Days using one that's turned off move to the first one left.
    static func setModes(_ modes: [CommuteMode], defaults: UserDefaults = .standard) {
        change(defaults) { $0.setModes(modes) }
    }

    // MARK: Times

    /// How long a drive, bus or bike ride takes.
    static func setMinutes(_ minutes: Int, for mode: CommuteMode, defaults: UserDefaults = .standard) {
        defaults.set(minutes, forKey: minutesKey(mode))
        change(defaults) { $0.setMinutes(minutes, for: mode) }
    }

    static func setShuttle(out: Int, home: Int, ride: Int, defaults: UserDefaults = .standard) {
        defaults.set(out, forKey: Pref.shuttleOut)
        defaults.set(home, forKey: Pref.shuttleHome)
        defaults.set(ride, forKey: minutesKey(.shuttle))
        change(defaults) { $0.setShuttle(out: out, home: home, ride: ride) }
    }

    /// The walk from home to where a ride leaves.
    static func setWalk(_ minutes: Int, for mode: CommuteMode, defaults: UserDefaults = .standard) {
        switch mode {
        case .shuttle: defaults.set(minutes, forKey: Pref.walkToStop)
        case .train: defaults.set(minutes, forKey: Pref.walkToStation)
        case .bus: defaults.set(minutes, forKey: busWalkKey)
        case .drive, .bike, .remote: return
        }
        change(defaults) { $0.setWalk(minutes, for: mode) }
    }

    // MARK: One day

    /// The kind of day that travels this way, starting from another one. Makes it if there isn't one yet;
    /// your usual week stays as it is.
    static func dayType(out: CommuteMode, back: CommuteMode, from id: String,
                        defaults: UserDefaults = .standard) -> String {
        let before = load(defaults: defaults)
        var after = before
        tidy(&after, keeping: id)
        let found = after.dayType(out: out, back: back, from: id)
        save(after, was: before, defaults: defaults)
        return found
    }

    // MARK: Undo

    /// Runs a change and hands back the way to undo it.
    static func undoable(defaults: UserDefaults = .standard, _ change: () -> Void) -> () -> Void {
        var keys = [patternKey, DayTypes.key, "pref.routines", "pref.timetableList", modesKey, backsKey, busWalkKey,
                    Pref.shuttleOut, Pref.shuttleHome, Pref.walkToStop, Pref.walkToStation]
        keys += CommuteMode.allCases.map { minutesKey($0) }
        var before: [String: Any] = [:]
        for key in keys { if let value = defaults.object(forKey: key) { before[key] = value } }
        change()
        return {
            for key in keys {
                if let value = before[key] {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
            Pref.bump()
        }
    }

    // MARK: Loading and saving

    static func load(defaults: UserDefaults = .standard) -> OneWeekMix {
        let types = DayTypes.all
        var routines: [String: [RoutineStep]] = [:]
        for info in types {
            if let type = DayType(rawValue: info.id) { routines[info.id] = Routines.steps(for: type) }
        }
        var answers = SetupAnswers()
        answers.workStart = MySchedule.workStart.totalMinutes
        answers.shuttleOut = MySchedule.shuttleOut.totalMinutes
        answers.shuttleHome = MySchedule.shuttleHome.totalMinutes
        answers.walkToStop = MySchedule.walkToStopMinutes
        answers.shuttleStop = defaults.string(forKey: Pref.shuttleStop) ?? ""
        answers.fromStation = defaults.string(forKey: Pref.homeStation) ?? ""
        answers.trainRide = MySchedule.caltrainRideMinutes
        answers.walkToStation = MySchedule.walkToStationMinutes
        answers.gymTravel = max(MySchedule.gymStart.totalMinutes - MySchedule.leaveForGym.totalMinutes, 0)
        answers.workoutLength = max(MySchedule.gymEnd.totalMinutes - MySchedule.gymStart.totalMinutes, 15)

        let saved = defaults.string(forKey: modesKey)
        var mix = OneWeekMix(types: types, routines: routines,
                             pattern: defaults.string(forKey: patternKey) ?? MySchedule.defaultPattern,
                             answers: answers, savedModes: saved.map(OneWeekMix.parse(modes:)),
                             backs: OneWeekMix.parse(backs: defaults.string(forKey: backsKey) ?? ""),
                             times: Timetables.times)
        mix.answers.workEnd = mix.usualWorkEnd
        for mode in CommuteMode.allCases {
            let typed = defaults.object(forKey: minutesKey(mode)) as? Int
            if typed != nil { mix.known.insert(mode) }
            guard let minutes = mix.minutes(for: mode) ?? typed else { continue }
            switch mode {
            case .drive: mix.answers.driveMinutes = minutes
            case .shuttle: mix.answers.shuttleRide = minutes
            case .bus: mix.answers.busRide = minutes
            case .bike: mix.answers.bikeMinutes = minutes
            case .train: mix.answers.trainRide = minutes
            case .remote: break
            }
        }
        if let walk = mix.walk(for: .bus) ?? (defaults.object(forKey: busWalkKey) as? Int) { mix.answers.walkToBus = walk }
        return mix
    }

    private static func change(_ defaults: UserDefaults, _ edit: (inout OneWeekMix) -> Void) {
        let before = load(defaults: defaults)
        var after = before
        tidy(&after)
        edit(&after)
        save(after, was: before, defaults: defaults)
    }

    /// Drops kinds of day this made earlier that no weekday or date uses any more, so they don't pile up.
    private static func tidy(_ mix: inout OneWeekMix, keeping id: String? = nil) {
        // Without an answer from the database, leave everything.
        guard let dates = typesOnDates() else { return }
        mix.onDates = dates
        mix.dropUnused(keeping: id)
    }

    /// The kinds of day picked for single dates.
    private static func typesOnDates() -> Set<String>? {
        let context = ModelContext(DataStore.shared)
        return withExtendedLifetime(context) { () -> Set<String>? in
            guard let rows = try? context.fetch(FetchDescriptor<DayTypeOverride>()) else { return nil }
            return Set(rows.map(\.typeRaw))
        }
    }

    private static func save(_ mix: OneWeekMix, was before: OneWeekMix, defaults: UserDefaults) {
        for info in before.types where !mix.types.contains(where: { $0.id == info.id }) {
            if let type = DayType(rawValue: info.id) { Routines.reset(type) }
        }
        if mix.types != before.types { DayTypes.save(mix.types) }
        // Only the ones that changed, so untouched built-in routines keep following your settings.
        for info in mix.types {
            guard let steps = mix.routines[info.id], steps != before.routines[info.id],
                  let type = DayType(rawValue: info.id) else { continue }
            addTimetables(for: steps, mix)
            Routines.save(steps, for: type)
        }
        if mix.pattern != before.pattern { defaults.set(mix.pattern.joined(separator: ","), forKey: patternKey) }
        if let modes = mix.savedModes, modes != before.savedModes {
            defaults.set(modes.map(\.rawValue).joined(separator: ","), forKey: modesKey)
        }
        if mix.backs != before.backs { defaults.set(OneWeekMix.text(of: mix.backs), forKey: backsKey) }
        Pref.bump()
    }

    /// A train you take for the first time needs somewhere to keep its times.
    private static func addTimetables(for steps: [RoutineStep], _ mix: OneWeekMix) {
        let ids = Set(steps.compactMap(\.timetableID))
        let have = Set(Timetables.all.map(\.id))
        guard !ids.isSubset(of: have) else { return }
        var answers = mix.answers
        answers.modes = [.train]
        let new = Setup.timetables(answers).filter { ids.contains($0.id) && !have.contains($0.id) }
        if !new.isEmpty { Timetables.save(Timetables.all + new) }
    }
}

// MARK: - A day in parts

/// A day's steps taken apart around work and training, so one part can change and the rest stays.
/// `compose` puts them back in the same order.
struct OneDayParts {
    enum Place { case none, morning, midday, evening }

    /// Anything before you set off that isn't travel.
    var before: [RoutineStep] = []
    var out: [RoutineStep] = []
    var work: RoutineStep?
    /// Between two stretches of work.
    var middle: [RoutineStep] = []
    var moreWork: RoutineStep?
    /// Steps on the same side of work as training, but ahead of it.
    var early: [RoutineStep] = []
    /// Getting to training.
    var go: [RoutineStep] = []
    var gym: RoutineStep?
    var place = Place.none
    /// After work or training, before the way home (a usual evening out).
    var after: [RoutineStep] = []
    var back: [RoutineStep] = []

    init(_ steps: [RoutineStep]) {
        var post = steps
        if let first = steps.firstIndex(where: { $0.kind == .work }),
           let last = steps.lastIndex(where: { $0.kind == .work }) {
            work = steps[first]
            var pre = Array(steps[..<first])
            post = Array(steps[(last + 1)...])
            if let found = Self.split(pre) {
                take(found, .morning)
                pre = found.after
            }
            let lead = pre.firstIndex { $0.kind.isTransit } ?? pre.count
            before = Array(pre[..<lead])
            out = Array(pre[lead...])
            if last > first {
                moreWork = steps[last]
                middle = Array(steps[(first + 1)..<last])
                if place == .none, let found = Self.split(middle) {
                    take(found, .midday)
                    middle = found.after
                }
            }
        }
        if place == .none, let found = Self.split(post) {
            take(found, .evening)
            post = found.after
        }
        let tail = post.lastIndex { !$0.kind.isTransit }.map { $0 + 1 } ?? 0
        after = Array(post[..<tail])
        back = Array(post[tail...])
    }

    private typealias Found = (early: [RoutineStep], go: [RoutineStep], gym: RoutineStep, after: [RoutineStep])

    private static func split(_ steps: [RoutineStep]) -> Found? {
        guard let index = steps.firstIndex(where: { $0.kind == .gym }) else { return nil }
        var start = index
        while start > 0, steps[start - 1].kind.isTransit { start -= 1 }
        return (Array(steps[..<start]), Array(steps[start..<index]), steps[index], Array(steps[(index + 1)...]))
    }

    private mutating func take(_ found: Found, _ place: Place) {
        early = found.early
        go = found.go
        gym = found.gym
        self.place = place
    }

    func compose() -> [RoutineStep] {
        var training: [RoutineStep] = early + go
        if let gym { training.append(gym) }
        var list: [RoutineStep] = []
        if place == .morning { list += training }
        list += before
        list += out
        if let work { list.append(work) }
        if place == .midday { list += training }
        list += middle
        if let moreWork { list.append(moreWork) }
        if place == .evening { list += training }
        list += after
        list += back
        return list
    }

    mutating func removeGym() {
        switch place {
        case .none: return
        case .morning: before = early + before
        case .midday: middle = early + middle
        case .evening: after = early + after
        }
        if place == .midday, middle.isEmpty, let more = moreWork {
            work?.endTime = more.endTime ?? more.time + more.duration
            moreWork = nil
        }
        early = []
        go = []
        gym = nil
        place = .none
    }

    var workEnd: Int? {
        get { (moreWork ?? work)?.endTime }
        set {
            if moreWork != nil { moreWork?.endTime = newValue } else { work?.endTime = newValue }
        }
    }

    /// The way home starts from somewhere other than work.
    var follows: Bool { place == .evening || !after.isEmpty }
}

// MARK: - The week

/// The kinds of day, their steps and your usual week as plain values, and the rules for changing them.
struct OneWeekMix {
    var types: [DayTypeInfo]
    var routines: [String: [RoutineStep]]
    /// Always seven: a kind-of-day id or "off".
    var pattern: [String]
    /// Used only for travel no saved day has yet.
    var answers: SetupAnswers
    var savedModes: [CommuteMode]?
    /// How you went home on a weekday before training moved it.
    var backs: [Int: CommuteMode]
    /// Ways of travelling whose times you typed in.
    var known: Set<CommuteMode> = []
    /// Kinds of day also picked for single dates: changing a weekday mustn't change those.
    var onDates: Set<String> = []
    var times: (String) -> [Int]

    static let madePrefix = "mix-"
    /// What `Setup` calls the way home when nothing you ride leaves after training.
    static let headHome = "Head home"

    init(types: [DayTypeInfo], routines: [String: [RoutineStep]], pattern: String, answers: SetupAnswers = SetupAnswers(),
         savedModes: [CommuteMode]? = nil, backs: [Int: CommuteMode] = [:], times: @escaping (String) -> [Int] = { _ in [] }) {
        self.types = types
        self.routines = routines
        var days = pattern.split(separator: ",").map(String.init)
        while days.count < 7 { days.append(DayPlanner.off) }
        self.pattern = Array(days.prefix(7))
        self.answers = answers
        self.savedModes = savedModes
        self.backs = backs
        self.times = times
    }

    // MARK: Reading

    /// Nil on a day off.
    func steps(on weekday: Int) -> [RoutineStep]? {
        guard pattern.indices.contains(weekday), types.contains(where: { $0.id == pattern[weekday] }) else { return nil }
        return routines[pattern[weekday]] ?? []
    }

    func training(on weekday: Int) -> Int? { steps(on: weekday).flatMap { training(in: $0)?.start } }

    func travel(on weekday: Int) -> (out: CommuteMode, back: CommuteMode)? { steps(on: weekday).flatMap { travel(in: $0) } }

    /// False while no day has a trip on it.
    var hasTrips: Bool {
        for weekday in 0..<7 {
            if let day = travel(on: weekday), day.out != .remote || day.back != .remote { return true }
        }
        return false
    }

    func travel(in steps: [RoutineStep]) -> (out: CommuteMode, back: CommuteMode)? {
        let day = OneDayParts(steps)
        guard day.work != nil else { return nil }
        guard let out = Self.mode(of: day.out) else {
            let walksHome = day.back.contains { $0.title == Self.headHome }
            return (.remote, walksHome ? .remote : Self.mode(of: day.back) ?? .remote)
        }
        return (out, Self.mode(of: day.back) ?? .remote)
    }

    /// After training, with nothing you ride left to take.
    func walksHome(on weekday: Int) -> Bool {
        OneDayParts(steps(on: weekday) ?? []).back.contains { $0.title == Self.headHome }
    }

    func training(in steps: [RoutineStep]) -> (start: Int, end: Int)? {
        OneDayParts(steps).gym.flatMap { span($0.id, in: steps) }
    }

    /// The main way of travelling in a trip, or nil when there's no travel in it.
    static func mode(of steps: [RoutineStep]) -> CommuteMode? {
        let kinds = Set(steps.map(\.kind).filter { $0.isTransit })
        if kinds.isEmpty { return nil }
        if kinds.contains(.caltrain) { return .train }
        if kinds.contains(.shuttle) { return .shuttle }
        if kinds.contains(.bus) || kinds.contains(.vta) { return .bus }
        if kinds.contains(.drive) { return .drive }
        if kinds.contains(.bike) { return .bike }
        // Setup's stand-in when the shuttle has stopped running by the time you've trained.
        return steps.contains { $0.title == headHome } ? .shuttle : .bike
    }

    private func span(_ id: String, in steps: [RoutineStep]) -> (start: Int, end: Int)? {
        guard let found = RoutineResolver.resolve(steps, timesFor: times).first(where: { $0.step.id == id }) else { return nil }
        return (start: found.start, end: found.end ?? found.start)
    }

    var modes: [CommuteMode] {
        var list: [CommuteMode] = savedModes ?? []
        func add(_ mode: CommuteMode) { if !list.contains(mode) { list.append(mode) } }
        if savedModes != nil {
            for weekday in 0..<7 {
                guard let day = travel(on: weekday) else { continue }
                for mode in [day.out, day.back] where mode != .remote { add(mode) }
            }
            return list
        }
        for info in types {
            guard let day = routines[info.id].flatMap({ travel(in: $0) }) else { continue }
            add(day.out)
            add(day.back)
        }
        return list
    }

    /// Saved days to copy real times from: the ones in your week first.
    private var donors: [OneDayParts] {
        var ids: [String] = []
        for id in pattern + types.map(\.id) where !ids.contains(id) { ids.append(id) }
        return ids.compactMap { routines[$0] }.map { OneDayParts($0) }
    }

    /// When work ends on a day you go straight home.
    var usualWorkEnd: Int {
        donors.first { $0.work != nil && !$0.follows && $0.workEnd != nil }?.workEnd ?? answers.workEnd
    }

    // MARK: Changing a weekday

    mutating func setTraining(_ time: Int?, on weekday: Int) {
        guard pattern.indices.contains(weekday), training(on: weekday) != time else { return }
        let steps = self.steps(on: weekday) ?? []
        let wasEvening = OneDayParts(steps).place == .evening
        let made = withTraining(time, in: steps, usualBack: backs[weekday])
        if time == nil {
            backs[weekday] = nil
        } else if !wasEvening, let day = travel(in: steps) {
            backs[weekday] = day.back
        }
        assign(made, to: weekday)
    }

    mutating func setTravel(out: CommuteMode, back: CommuteMode, on weekday: Int) {
        guard pattern.indices.contains(weekday) else { return }
        if let now = travel(on: weekday), now.out == out, now.back == back { return }
        let made = traveling(out: out, back: back, in: steps(on: weekday) ?? [])
        backs[weekday] = nil
        assign(made, to: weekday)
    }

    mutating func setOff(on weekday: Int) {
        guard pattern.indices.contains(weekday), let steps = self.steps(on: weekday) else { return }
        backs[weekday] = nil
        guard let time = training(in: steps)?.start else {
            pattern[weekday] = DayPlanner.off
            return
        }
        assign(withTraining(time, in: []), to: weekday)
    }

    mutating func setModes(_ modes: [CommuteMode]) {
        savedModes = modes
        backs = backs.filter { $0.value == .remote || modes.contains($0.value) }
        let first = modes.first { $0 != .remote } ?? .remote
        for weekday in 0..<7 {
            guard let day = travel(on: weekday) else { continue }
            let out = day.out == .remote || modes.contains(day.out) ? day.out : first
            let back = day.back == .remote || modes.contains(day.back) ? day.back : first
            setTravel(out: out, back: back, on: weekday)
        }
    }

    /// The kind of day for one date, without touching the week.
    mutating func dayType(out: CommuteMode, back: CommuteMode, from id: String) -> String {
        let made = Self.withOwnIDs(traveling(out: out, back: back, in: routines[id] ?? []))
        if let same = find(made) { return same }
        return add(made)
    }

    // MARK: Which kind of day

    /// What makes two kinds of day the same to you.
    private struct Signature: Equatable {
        var works: Bool
        var out: CommuteMode?
        var back: CommuteMode?
        /// When you set off, so an early shuttle isn't swapped for a late one.
        var leaves: Int?
        var training: Int?
        var others: [String]
    }

    private func signature(of steps: [RoutineStep]) -> Signature {
        let day = travel(in: steps)
        // Without work there's no "there and back", so any travel counts as itself.
        let others = steps.filter { step in
            if step.kind == .work || step.kind == .gym { return false }
            return day == nil || !step.kind.isTransit
        }
        let first = day == nil ? nil : OneDayParts(steps).out.first
        let leaves = first.flatMap { span($0.id, in: steps)?.start }
        return Signature(works: day != nil, out: day?.out, back: day?.back, leaves: leaves,
                         training: training(in: steps)?.start,
                         others: others.map { $0.title.lowercased() })
    }

    private func find(_ steps: [RoutineStep]) -> String? {
        let wanted = signature(of: steps)
        var best: String?
        var most = -1
        for id in pattern + types.map(\.id) {
            guard types.contains(where: { $0.id == id }), let have = routines[id], signature(of: have) == wanted else { continue }
            // If more than one fits, the one with the most steps exactly like these.
            let same = steps.filter { have.contains($0) }.count
            if same > most {
                best = id
                most = same
            }
        }
        return best
    }

    /// Removes the ones this made that are no longer on a weekday or a date.
    mutating func dropUnused(keeping id: String?) {
        let gone = types.map(\.id).filter {
            $0.hasPrefix(Self.madePrefix) && $0 != id && !pattern.contains($0) && !onDates.contains($0)
        }
        types.removeAll { gone.contains($0.id) }
        for id in gone { routines[id] = nil }
    }

    private mutating func add(_ steps: [RoutineStep]) -> String {
        let used = types.compactMap { info -> Int? in
            info.id.hasPrefix(Self.madePrefix) ? Int(info.id.dropFirst(Self.madePrefix.count)) : nil
        }
        let id = Self.madePrefix + String((used.max() ?? 0) + 1)
        types.append(info(id: id, for: steps))
        routines[id] = steps
        return id
    }

    private mutating func assign(_ made: [RoutineStep], to weekday: Int) {
        let steps = Self.withOwnIDs(made)
        if !steps.isEmpty, let id = find(steps) {
            pattern[weekday] = id
            return
        }
        guard made.contains(where: { !$0.kind.isTransit }) else {
            pattern[weekday] = DayPlanner.off
            return
        }
        // One this made earlier for this weekday alone can change; any other gets copied.
        let current = pattern[weekday]
        if current.hasPrefix(Self.madePrefix), !onDates.contains(current), pattern.filter({ $0 == current }).count == 1,
           let index = types.firstIndex(where: { $0.id == current }) {
            types[index] = info(id: current, for: steps)
            routines[current] = steps
            return
        }
        let id = add(steps)
        pattern[weekday] = id
    }

    /// Two steps copied from different days can share an id; check-offs need them apart.
    private static func withOwnIDs(_ steps: [RoutineStep]) -> [RoutineStep] {
        var seen = Set<String>()
        return steps.map { step in
            var copy = step
            if !seen.insert(step.id).inserted {
                copy.id = UUID().uuidString
                seen.insert(copy.id)
            }
            return copy
        }
    }

    private func info(id: String, for steps: [RoutineStep]) -> DayTypeInfo {
        let trains = steps.contains { $0.kind == .gym }
        guard let day = travel(in: steps) else {
            return DayTypeInfo(id: id, name: trains ? "Training only" : "Your own day", short: trains ? "Training" : "Own", color: .gym)
        }
        let out = Self.name(of: day.out), back = Self.name(of: day.back)
        var name = out + " there, " + back.lowercased() + " back"
        if day.out == day.back { name = day.out == .remote ? "Work from home" : out + " both ways" }
        if trains { name += ", with training" }
        return DayTypeInfo(id: id, name: name, short: trains ? "Training" : out, color: trains ? .gym : Self.color(of: day.out))
    }

    static func name(of mode: CommuteMode) -> String {
        switch mode {
        case .drive: return "Drive"
        case .shuttle: return "Shuttle"
        case .train: return "Train"
        case .bus: return "Bus"
        case .bike: return "Bike"
        case .remote: return "Home"
        }
    }

    /// The same colors `Setup` gives them.
    private static func color(of mode: CommuteMode) -> DayColor {
        switch mode {
        case .drive: return .water
        case .shuttle: return .commute
        case .train: return .caltrain
        case .bus: return .sleep
        case .bike: return .food
        case .remote: return .focus
        }
    }

    // MARK: Changing a day's steps

    /// The day with training at a time, or without it. In the evening the way home follows training;
    /// `usualBack` is how you go home without it, when that's known.
    func withTraining(_ time: Int?, in steps: [RoutineStep], usualBack: CommuteMode? = nil) -> [RoutineStep] {
        var day = OneDayParts(steps)
        let usual = trainingDefaults
        let old = training(in: steps)
        if day.work == nil, let old, let last = day.go.last, let there = span(last.id, in: steps)?.end, old.start - there > 30 {
            // A ride that's over long before isn't the way to training.
            day.early += day.go
            day.go = []
        }
        let oldGo = day.go, oldGym = day.gym, oldBack = day.back
        let oldEarly: [RoutineStep] = day.place == .evening ? day.early : []
        let travelTime: Int
        if let old, let first = oldGo.first.flatMap({ span($0.id, in: steps) }) {
            travelTime = max(old.start - first.start, 0)
        } else {
            travelTime = usual.travel
        }
        let wasEvening = day.place == .evening && day.work != nil
        let out = Self.mode(of: day.out)
        let usualWay = usualBack ?? travel(in: steps)?.back ?? .remote
        let atHome = out == nil && usualWay == .remote
        day.removeGym()

        if wasEvening, day.after.isEmpty {
            var home = usualBack
            if home == nil {
                // The shuttle is what training replaced, so it comes back.
                home = out == .shuttle ? .shuttle : Self.mode(of: oldBack)
            }
            let found = backSteps(atHome ? .remote : (home ?? .remote))
            day.back = found.steps
            day.workEnd = found.workEnd
        } else if wasEvening, let old, let end = day.workEnd, end >= old.start - travelTime {
            // Work stopped early to train.
            day.workEnd = max(end, usualWorkEnd)
        }
        guard let time else { return day.compose() }

        let oldLength = old.map { $0.end - $0.start } ?? 0
        let length = oldLength > 0 ? oldLength : usual.length
        var gym = oldGym ?? usual.gym
        gym.timing = .fixed
        gym.time = time
        gym.readyAfterPrevious = false
        gym.gap = 0
        gym.timetableID = nil
        gym.endTime = nil
        gym.duration = length
        day.gym = gym

        guard let work = day.work, let start = span(work.id, in: day.compose())?.start else {
            day.place = .evening
            day.go = Self.go(oldGo, leaving: time - travelTime, minutes: travelTime)
            if oldGym == nil {
                // In between what's already on that day.
                let rest: [RoutineStep] = day.after + day.back
                let resolved = RoutineResolver.resolve(rest, timesFor: times)
                let cut = resolved.firstIndex(where: { $0.start >= time }) ?? rest.count
                day.early = Array(rest[..<cut])
                day.after = Array(rest[cut...])
                day.back = []
            } else {
                day.early = oldEarly
                day.after = Array(day.after.dropFirst(oldEarly.count))
                if day.after.isEmpty {
                    day.back = Self.following(day.back)
                } else {
                    day.after = Self.following(day.after)
                }
            }
            return day.compose()
        }
        let lastWork = day.moreWork ?? work
        let end = span(lastWork.id, in: day.compose())?.end ?? usualWorkEnd

        if time < start {
            day.place = .morning
        } else if day.moreWork == nil, time + length + 60 <= end {
            // At least an hour of work left afterwards: training sits in the middle of the workday.
            var later = work
            later.id = "work-2"
            later.timing = .fixed
            later.time = time + length
            later.endTime = end
            day.moreWork = later
            day.work?.endTime = time
            day.place = .midday
        } else if var later = day.moreWork, time + length + 60 <= end {
            // The day already has a break in it: train in that, or over the second stretch of work.
            let firstEnd = span(work.id, in: day.compose())?.end ?? time
            if time < firstEnd {
                day.work?.endTime = time
            } else {
                day.early = day.middle
                day.middle = []
            }
            if later.timing == .fixed, time < later.time {
                later.time = max(later.time, time + length)
                day.moreWork = later
            }
            day.place = .midday
        } else {
            let leave = time - travelTime
            day.place = .evening
            day.workEnd = max(min(end, leave), start)
            day.early = oldEarly
            day.after = Array(day.after.dropFirst(oldEarly.count))
            if !oldGo.isEmpty || !atHome {
                day.go = Self.go(oldGo.isEmpty ? usual.go : oldGo, leaving: leave, minutes: travelTime)
            }
            if !day.after.isEmpty {
                day.after = Self.following(day.after)
            } else if wasEvening, atHome || Self.mode(of: oldBack) != .shuttle {
                day.back = Self.following(oldBack)
            } else {
                day.back = homeAfterTraining(day.back, out: out, ends: time + length)
            }
        }
        return day.compose()
    }

    /// The day with another way there or back. Sides that stay the same keep their own steps.
    func traveling(out: CommuteMode, back: CommuteMode, in steps: [RoutineStep]) -> [RoutineStep] {
        guard let now = travel(in: steps) else {
            let day = traveling(out: out, back: back, in: [workStep])
            guard let time = training(in: steps)?.start else { return day }
            return withTraining(time, in: day)
        }
        var day = OneDayParts(steps)
        let trained = training(in: steps)
        // When the last thing before the way home is over.
        let ends = (day.after.last ?? day.gym).flatMap { span($0.id, in: steps)?.end }
        if now.out != out {
            day.out = day.out.filter { !$0.kind.isTransit } + outSteps(out)
        }
        let leaves: CommuteMode? = out == .remote ? nil : out
        if now.back != back {
            if !day.follows {
                let found = backSteps(back)
                day.back = found.steps
                day.workEnd = found.workEnd
            } else if back == .remote {
                day.back = []
            } else if back == .shuttle, let ends {
                day.back = homeAfterTraining(backSteps(.shuttle).steps, out: leaves, ends: ends)
            } else {
                day.back = afterSteps(back, out: leaves)
            }
        }
        if day.place == .evening, let trained {
            if out == .remote {
                day.go = []
            } else if day.go.isEmpty {
                let usual = trainingDefaults
                let leave = trained.start - usual.travel
                day.go = Self.go(usual.go, leaving: leave, minutes: usual.travel)
                if let work = day.work, let end = day.workEnd { day.workEnd = max(min(end, leave), work.time) }
            }
        }
        // Training that followed another step stays at its time when that step changes.
        if let trained, training(in: day.compose())?.start != trained.start {
            day.gym?.timing = .fixed
            day.gym?.time = trained.start
        }
        return day.compose()
    }

    // MARK: Pieces of a day

    /// How you usually train after work: getting there, the session, and how long each takes.
    private var trainingDefaults: (go: [RoutineStep], gym: RoutineStep, travel: Int, length: Int) {
        for day in donors where day.place == .evening && day.work != nil {
            guard let gym = day.gym, let time = span(gym.id, in: day.compose()), let first = day.go.first,
                  let leave = span(first.id, in: day.compose()) else { continue }
            let length = time.end - time.start
            return (day.go, gym, max(time.start - leave.start, 0), length > 0 ? length : answers.workoutLength)
        }
        let go = RoutineStep(id: "go", title: "Head to the gym", kind: .walk, duration: answers.gymTravel)
        let gym = RoutineStep(id: "gym", title: "Gym", kind: .gym, duration: answers.workoutLength, isDeparture: false)
        return ([go], gym, answers.gymTravel, answers.workoutLength)
    }

    private static func go(_ steps: [RoutineStep], leaving: Int, minutes: Int) -> [RoutineStep] {
        guard var first = steps.first else { return [] }
        first.timing = .fixed
        first.time = leaving
        first.endTime = nil
        if steps.count == 1 {
            first.duration = minutes
            // Older routines say which shuttle to skip here; it may not be true on this day.
            first.note = ""
        }
        return [first] + steps.dropFirst()
    }

    /// Steps that start when the one before them ends.
    private static func following(_ steps: [RoutineStep]) -> [RoutineStep] {
        guard var first = steps.first else { return [] }
        switch first.timing {
        case .firstAfter:
            first.readyAfterPrevious = true
        case .fixed:
            first.timing = .afterPrevious
            first.gap = first.walkMinutes
        case .afterPrevious, .lastBefore, .inTimeForNext:
            break
        }
        return [first] + steps.dropFirst()
    }

    /// Keeps a ride that leaves late enough, else finds one that follows training.
    private func homeAfterTraining(_ back: [RoutineStep], out: CommuteMode?, ends: Int) -> [RoutineStep] {
        guard let first = back.first, let mode = Self.mode(of: back) else { return [] }
        let scheduled: Set<StepKind> = [.shuttle, .bus, .vta, .caltrain]
        if first.timing == .fixed, scheduled.contains(first.kind), first.time - first.walkMinutes >= ends { return back }
        return afterSteps(mode, out: out)
    }

    private func afterSteps(_ mode: CommuteMode, out: CommuteMode?) -> [RoutineStep] {
        if mode == .remote { return [] }
        let evenings = donors.filter { $0.place == .evening && $0.work != nil && !$0.back.isEmpty }
        if mode == .shuttle {
            // The shuttle has gone by then: go home the way you do on another day you train.
            let allowed = savedModes
            let same = evenings.first { day in
                guard let home = Self.mode(of: day.back), home != .shuttle, Self.mode(of: day.out) == out else { return false }
                return allowed?.contains(home) ?? true
            }
            if let same { return Self.following(same.back) }
            if (savedModes ?? modes).contains(.train) { return afterSteps(.train, out: out) }
        } else if let same = evenings.first(where: { Self.mode(of: $0.back) == mode }) {
            return Self.following(same.back)
        }
        let leg = Setup.homeLeg(mode, from: "the gym", timetable: Setup.trainHome, travel: answers.gymTravel, answers)
        return withRealTrain([leg], home: true)
    }

    private func outSteps(_ mode: CommuteMode) -> [RoutineStep] {
        if mode == .remote { return [] }
        if let same = donors.first(where: { $0.work != nil && Self.mode(of: $0.out) == mode }) {
            return same.out.filter { $0.kind.isTransit }
        }
        return withRealTrain(Setup.outbound(mode, answers), home: false)
    }

    /// Straight home from work, and when work ends to make it.
    private func backSteps(_ mode: CommuteMode) -> (steps: [RoutineStep], workEnd: Int) {
        if mode == .remote { return ([], usualWorkEnd) }
        if let same = donors.first(where: { $0.work != nil && !$0.follows && Self.mode(of: $0.back) == mode }) {
            return (same.back, same.workEnd ?? usualWorkEnd)
        }
        let end = mode == .shuttle ? min(answers.shuttleHome, answers.workEnd) : answers.workEnd
        return (withRealTrain(Setup.inbound(mode, answers), home: true), end)
    }

    /// Setup's train steps with the line, ride and timetable you already use that way.
    private func withRealTrain(_ steps: [RoutineStep], home: Bool) -> [RoutineStep] {
        let rides = donors.flatMap { home ? $0.back : $0.out }
        guard let real = rides.first(where: { $0.kind == .caltrain && $0.timetableID != nil }) else { return steps }
        return steps.map { step in
            guard step.kind == .caltrain else { return step }
            var copy = step
            copy.title = real.title
            copy.timetableID = real.timetableID
            copy.duration = real.duration
            copy.note = real.note
            return copy
        }
    }

    private var workStep: RoutineStep {
        var step = donors.compactMap(\.work).first
            ?? RoutineStep(id: "work", title: "Work", kind: .work, time: answers.workStart, isDeparture: false)
        step.id = "work"
        step.endTime = usualWorkEnd
        return step
    }

    // MARK: Times

    private static func kinds(of mode: CommuteMode) -> Set<StepKind> {
        switch mode {
        case .drive: return [.drive]
        case .shuttle: return [.shuttle]
        case .train: return [.caltrain]
        case .bus: return [.bus, .vta]
        case .bike: return [.bike, .walk]
        case .remote: return []
        }
    }

    /// The steps that ride this way, on trips where it's the main way.
    private func rides(_ mode: CommuteMode, out: Bool) -> [RoutineStep] {
        let kinds = Self.kinds(of: mode)
        return donors.map { out ? $0.out : $0.back }
            .filter { Self.mode(of: $0) == mode }
            .flatMap { $0 }
            .filter { kinds.contains($0.kind) }
    }

    /// Ride time, from the days that use it.
    func minutes(for mode: CommuteMode) -> Int? {
        (rides(mode, out: true) + rides(mode, out: false)).first { $0.duration > 0 }?.duration
    }

    /// The walk from home to where it leaves.
    func walk(for mode: CommuteMode) -> Int? {
        donors.first { $0.work != nil && Self.mode(of: $0.out) == mode }?.out.first { $0.kind.isTransit }?.walkMinutes
    }

    /// Your shuttle's times, where a day has them.
    var shuttleTimes: (out: Int?, home: Int?) {
        (rides(.shuttle, out: true).first { $0.timing == .fixed }?.time,
         rides(.shuttle, out: false).first { $0.timing == .fixed }?.time)
    }

    /// The timetables your rides use, there first.
    var timetables: (out: [String], back: [String]) {
        func unique(_ steps: [RoutineStep]) -> [String] {
            var ids: [String] = []
            for id in steps.compactMap(\.timetableID) where !ids.contains(id) { ids.append(id) }
            return ids
        }
        return (unique(donors.flatMap(\.out)), unique(donors.flatMap(\.back)))
    }

    /// True once Daily has real times for a way of travelling, so it can say when to leave.
    func knows(_ mode: CommuteMode) -> Bool {
        known.contains(mode) || !rides(mode, out: true).isEmpty || !rides(mode, out: false).isEmpty
    }

    /// False for a shuttle that has left before you finish training, or an evening out.
    func leavesInTime(_ mode: CommuteMode, in steps: [RoutineStep]) -> Bool {
        let day = OneDayParts(steps)
        guard mode == .shuttle, day.follows, let last = day.after.last ?? day.gym,
              let ends = span(last.id, in: steps)?.end else { return true }
        return shuttleHome >= ends
    }

    var shuttleHome: Int { shuttleTimes.home ?? answers.shuttleHome }

    mutating func setMinutes(_ minutes: Int, for mode: CommuteMode) {
        edit(mode) { step, isOut in
            guard step.duration != minutes else { return }
            // Keep arriving when you did.
            if isOut, step.timing == .fixed { step.time += step.duration - minutes }
            step.duration = minutes
        }
    }

    mutating func setShuttle(out: Int, home: Int, ride: Int) {
        // Work ends when the shuttle leaves, on days it did before.
        for (id, steps) in routines {
            var day = OneDayParts(steps)
            guard !day.follows, let end = day.workEnd, Self.mode(of: day.back) == .shuttle,
                  day.back.contains(where: { $0.kind == .shuttle && $0.timing == .fixed && $0.time == end }) else { continue }
            day.workEnd = home
            routines[id] = day.compose()
        }
        edit(.shuttle) { step, isOut in
            guard step.timing == .fixed else { return }
            step.time = isOut ? out : home
            step.duration = ride
        }
    }

    mutating func setWalk(_ minutes: Int, for mode: CommuteMode) {
        for (id, steps) in routines {
            var day = OneDayParts(steps)
            guard day.work != nil, Self.mode(of: day.out) == mode,
                  let index = day.out.firstIndex(where: { $0.kind.isTransit }) else { continue }
            day.out[index].walkMinutes = minutes
            routines[id] = day.compose()
        }
    }

    /// Changes the ride itself on every trip that goes this way; other legs keep their own times.
    private mutating func edit(_ mode: CommuteMode, _ change: (inout RoutineStep, Bool) -> Void) {
        let kinds = Self.kinds(of: mode)
        func ride(_ steps: [RoutineStep]) -> Int? {
            guard Self.mode(of: steps) == mode else { return nil }
            return steps.firstIndex { kinds.contains($0.kind) && $0.duration > 0 } ?? steps.firstIndex { kinds.contains($0.kind) }
        }
        for (id, steps) in routines {
            var day = OneDayParts(steps)
            if let index = ride(day.out) { change(&day.out[index], true) }
            if let index = ride(day.back) { change(&day.back[index], false) }
            routines[id] = day.compose()
        }
    }

    // MARK: As text

    static func parse(modes text: String) -> [CommuteMode] {
        text.split(separator: ",").compactMap { CommuteMode(rawValue: String($0)) }
    }

    /// "0:shuttle,3:train".
    static func parse(backs text: String) -> [Int: CommuteMode] {
        var map: [Int: CommuteMode] = [:]
        for part in text.split(separator: ",") {
            let pair = part.split(separator: ":")
            guard pair.count == 2, let day = Int(pair[0]), let mode = CommuteMode(rawValue: String(pair[1])) else { continue }
            map[day] = mode
        }
        return map
    }

    static func text(of backs: [Int: CommuteMode]) -> String {
        backs.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.rawValue)" }.joined(separator: ",")
    }
}
