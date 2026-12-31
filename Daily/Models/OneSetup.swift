import Foundation

/// The rules behind the new look's first run: which days you train, how you travel, and turning that into
/// the kinds of day, routines and week the rest of the app reads. `Setup` still does most of the building;
/// this adds what it can't make by itself: workouts on days off or before work, and a different ride home.
///
/// Weekdays count like `DayPlanner.pattern`: 0 is Monday, 6 is Sunday. Times are minutes after midnight.
enum OneSetup {
    static let weekdayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    static let gymPerWeekKey = "pref.gymPerWeek"
    static let patternKey = "weekPattern"

    /// One weekday: how you get to work and back, and when you train.
    struct Day: Hashable {
        /// Nil is a day without work; `.remote` is working at home.
        var out: CommuteMode? = nil
        var back: CommuteMode? = nil
        var train: Int? = nil

        var isOff: Bool { out == nil && train == nil }
        /// There and back, without the empty ones.
        var ways: [CommuteMode] { [out, back].compactMap { $0 } }
    }

    /// The week as it's saved now, for running setup again.
    struct Saved: Equatable {
        var types: [DayTypeInfo]
        var routines: [String: [RoutineStep]]
        /// Seven kind-of-day ids, or "off".
        var week: [String]
        var days: [Day]
        /// From the first weekday with work; nil when there is none.
        var workStart: Int?
        var workEnd: Int?

        var trainingDays: [Int] { days.indices.filter { days[$0].train != nil } }
    }

    struct Plan: Equatable {
        var types: [DayTypeInfo]
        var routines: [String: [RoutineStep]]
        var week: [String]
        var days: [Day]
        /// A dinner time that fits after training. Only on a first run.
        var dinner: Int?
    }

    // MARK: - What's saved

    /// Nil before setup has been done once.
    static func saved(defaults: UserDefaults = .standard) -> Saved? {
        guard defaults.bool(forKey: Setup.doneKey) else { return nil }
        return read(pattern: defaults.string(forKey: patternKey) ?? MySchedule.defaultPattern)
    }

    static func read(pattern: String) -> Saved {
        var routines: [String: [RoutineStep]] = [:]
        for type in DayType.allCases { routines[type.rawValue] = Routines.steps(for: type) }
        let parts = pattern.split(separator: ",").map(String.init)
        let week: [String] = (0..<7).map { index in
            guard index < parts.count, routines[parts[index]] != nil else { return DayPlanner.off }
            return parts[index]
        }
        let days: [Day] = week.map { Self.day(from: routines[$0] ?? []) }
        // A day without training says when work really ends; training days often stop early.
        let working = (0..<7).filter { days[$0].out != nil }
        let model = working.first { days[$0].train == nil } ?? working.first
        // A lunchtime workout splits work in two.
        let work: [RoutineStep] = (model.flatMap { routines[week[$0]] } ?? []).filter { $0.kind == .work }
        return Saved(types: DayTypes.all, routines: routines, week: week, days: days,
                     workStart: work.first?.time, workEnd: work.last?.endTime)
    }

    /// Reads a routine back as a day: the main ride before work, the main ride after it, and the workout.
    static func day(from steps: [RoutineStep], timesFor: (String) -> [Int] = Timetables.times) -> Day {
        let workout = RoutineResolver.resolve(steps, timesFor: timesFor).first { $0.step.kind == .gym }
        guard let work = steps.firstIndex(where: { $0.kind == .work }),
              let lastWork = steps.lastIndex(where: { $0.kind == .work }) else {
            return Day(train: workout?.start)
        }
        let before: [StepKind] = steps[..<work].map { $0.kind }
        let out: CommuteMode = mainMode(before) ?? (before.contains(.walk) ? .bike : .remote)
        guard out != .remote else { return Day(out: .remote, back: .remote, train: workout?.start) }

        // Getting to the gym isn't part of the way home.
        var home = Array(steps[(lastWork + 1)...])
        if let gym = home.firstIndex(where: { $0.kind == .gym }) { home = Array(home[(gym + 1)...]) }
        var back: CommuteMode? = mainMode(home.map { $0.kind })
        // What Setup writes when the shuttle would have been the way home from the gym.
        if back == nil, home.contains(where: { $0.title == "Head home" }) { back = .shuttle }
        return Day(out: out, back: back ?? out, train: workout?.start)
    }

    private static func mainMode(_ kinds: [StepKind]) -> CommuteMode? {
        if kinds.contains(.caltrain) { return .train }
        if kinds.contains(.shuttle) { return .shuttle }
        if kinds.contains(.bus) || kinds.contains(.vta) { return .bus }
        if kinds.contains(.drive) { return .drive }
        if kinds.contains(.bike) { return .bike }
        return nil
    }

    // MARK: - The answers while you're in setup

    struct Draft: Equatable {
        var saved: Saved?
        var days: [Day] = Array(repeating: Day(), count: 7)
        var trainTime = 17 * 60 + 30
        var commute = true
        /// How `commute` was when setup opened. Leaving it off then doesn't touch your rides.
        var commuteWas = true
        var calendar = true
        var photo = false
        var photoWas = false
        var water = false
        /// In the order of `CommuteMode`, without working at home.
        var modes: [CommuteMode] = []
        var workStart = 9 * 60
        var workEnd = 17 * 60
        /// False until there's a real shuttle to go by; its times are guessed from work then.
        var knowsShuttle = false
        /// Ride lengths, stops and the rest that setup doesn't ask about.
        var details = SetupAnswers()

        var trainingCount: Int { days.filter { $0.train != nil }.count }

        /// Whether dinner comes after every workout, when it can be this late at most.
        func dinnerFits(by latest: Int) -> Bool {
            days.compactMap { $0.train }.allSatisfy { $0 < 12 * 60 || $0 + details.workoutLength <= latest }
        }

        /// The days as they'll be saved.
        var finalDays: [Day] {
            guard !commute, commuteWas else { return days }
            return days.indices.map { index in
                var day = days[index]
                // Work stays on your day; only the rides go.
                let works = saved?.days[index].out != nil
                day.out = works ? .remote : nil
                day.back = day.out
                return day
            }
        }

        // MARK: Taps

        mutating func toggleTraining(_ weekday: Int) {
            if days[weekday].train != nil {
                // Without the workout there's no reason to go home another way.
                days[weekday].train = nil
                days[weekday].back = days[weekday].out
            } else if let old = saved?.days[weekday], old.train == trainTime, old.out == days[weekday].out {
                days[weekday] = old
            } else {
                days[weekday].train = trainTime
                suggestRideHome(weekday)
            }
        }

        mutating func setTrainTime(_ minutes: Int) {
            trainTime = minutes
            for index in days.indices where days[index].train != nil { days[index].train = minutes }
        }

        mutating func toggle(_ mode: CommuteMode) {
            if modes.contains(mode) {
                modes.removeAll { $0 == mode }
                let next = modes.first
                for index in days.indices {
                    if days[index].out == mode { days[index].out = next }
                    if days[index].back == mode { days[index].back = days[index].out == nil ? nil : next }
                }
            } else {
                let isFirst = modes.isEmpty
                modes = CommuteMode.allCases.filter { modes.contains($0) || $0 == mode }
                if isFirst {
                    for index in 0..<5 where days[index].out == nil {
                        days[index].out = mode
                        days[index].back = mode
                    }
                }
                if mode == .train || mode == .shuttle {
                    for index in days.indices { suggestRideHome(index) }
                }
            }
        }

        /// The next way there: each one you use, then home, then no work.
        mutating func tapOut(_ weekday: Int) {
            let options: [CommuteMode?] = modes.map { Optional($0) } + [CommuteMode.remote, nil]
            let next: CommuteMode? = OneSetup.next(after: days[weekday].out, in: options)
            days[weekday].out = next
            if next == nil || next == CommuteMode.remote {
                days[weekday].back = next
            } else if days[weekday].back == nil || days[weekday].back == CommuteMode.remote {
                days[weekday].back = next
            }
        }

        mutating func tapBack(_ weekday: Int) {
            guard let first = modes.first else { return }
            guard let out = days[weekday].out, out != .remote else {
                days[weekday].out = first
                days[weekday].back = first
                return
            }
            days[weekday].back = OneSetup.next(after: days[weekday].back ?? out, in: modes)
        }

        /// The last shuttle has usually left by the time you've trained, so take the train if you use one.
        private mutating func suggestRideHome(_ weekday: Int) {
            let day = days[weekday]
            guard let train = day.train, day.out == .shuttle, day.back == .shuttle, modes.contains(.train),
                  OneSetup.place(of: train, start: workStart, end: workEnd, length: details.workoutLength) == .after
            else { return }
            days[weekday].back = .train
        }
    }

    static func next<T: Equatable>(after value: T, in list: [T]) -> T {
        guard !list.isEmpty else { return value }
        guard let index = list.firstIndex(of: value) else { return list[0] }
        return list[(index + 1) % list.count]
    }

    /// Starts from what's saved, or from scratch on a first run.
    static func draft(defaults: UserDefaults = .standard) -> Draft {
        var draft = Draft()
        // "Train" fits any line; live times come from the stops picked in Commute settings.
        draft.details.trainLine = "Train"
        guard let saved = Self.saved(defaults: defaults) else { return draft }
        draft.saved = saved
        draft.days = saved.days
        draft.trainTime = saved.days.compactMap(\.train).first ?? draft.trainTime
        // Ways you turned on in Commute settings count too, used this week or not.
        let used: [CommuteMode] = saved.days.flatMap { $0.ways }
        let on: [CommuteMode] = OneWeekMix.parse(modes: defaults.string(forKey: DayMix.modesKey) ?? "")
        draft.modes = CommuteMode.allCases.filter { $0 != .remote && (used.contains($0) || on.contains($0)) }
        draft.workStart = saved.workStart ?? draft.workStart
        draft.workEnd = saved.workEnd ?? draft.workEnd
        draft.commute = !draft.modes.isEmpty && (defaults.object(forKey: OneThing.commuteKey) as? Bool ?? true)
        draft.commuteWas = draft.commute
        draft.calendar = defaults.bool(forKey: CalendarSync.showKey)
        draft.photo = defaults.bool(forKey: OneThing.photoKey)
        draft.photoWas = draft.photo
        draft.water = defaults.bool(forKey: OneThing.waterKey)
        draft.knowsShuttle = defaults.object(forKey: Pref.shuttleOut) != nil
            || saved.routines.values.contains { steps in steps.contains { $0.kind == .shuttle } }
        draft.details = Self.details(from: saved, defaults: defaults)
        return draft
    }

    /// Ride lengths and stops from the routines you have, so a new day starts from them.
    private static func details(from saved: Saved, defaults: UserDefaults) -> SetupAnswers {
        var a = SetupAnswers()
        a.trainLine = "Train"
        if defaults.object(forKey: Pref.shuttleOut) != nil { a.shuttleOut = MySchedule.shuttleOut.totalMinutes }
        if defaults.object(forKey: Pref.shuttleHome) != nil { a.shuttleHome = MySchedule.shuttleHome.totalMinutes }
        a.shuttleStop = defaults.string(forKey: Pref.shuttleStop) ?? ""
        a.fromStation = defaults.string(forKey: Pref.homeStation) ?? ""

        // The week's own routines first, then the ones you don't use now.
        let ids = saved.week + saved.types.map(\.id)
        let steps: [RoutineStep] = ids.flatMap { saved.routines[$0] ?? [] }
        func first(_ kind: StepKind) -> RoutineStep? { steps.first { $0.kind == kind && $0.duration > 0 } }

        if let ride = first(.drive) { a.driveMinutes = ride.duration }
        if let ride = first(.shuttle) {
            a.shuttleRide = ride.duration
            a.walkToStop = ride.walkMinutes
        }
        if let ride = first(.caltrain) {
            a.trainRide = ride.duration
            if ride.walkMinutes > 0 { a.walkToStation = ride.walkMinutes }
            a.trainLine = line(in: ride.title, fallback: "Train")
        }
        if let ride = first(.bus) {
            a.busRide = ride.duration
            a.walkToBus = ride.walkMinutes
            a.busLine = line(in: ride.title, fallback: "Bus")
        }
        if let ride = first(.bike) { a.bikeMinutes = ride.duration }
        // Older routines say when a workout ends, not how long it is. Backwards, so the week's own come last and win.
        for id in ids.reversed() {
            let day = RoutineResolver.resolve(saved.routines[id] ?? [])
            guard let workout = day.first(where: { $0.step.kind == .gym }) else { continue }
            if let end = workout.end, end > workout.start { a.workoutLength = end - workout.start }
            if let go = day.first(where: { $0.step.id == "go" }), go.start < workout.start { a.gymTravel = workout.start - go.start }
        }
        return a
    }

    /// "Caltrain to Sunnyvale" and "Caltrain home" → "Caltrain".
    static func line(in title: String, fallback: String) -> String {
        var name = title.components(separatedBy: " to ").first ?? title
        if name.hasSuffix(" home") { name = String(name.dropLast(5)) }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? fallback : name
    }

    // MARK: - Building days

    enum Place { case before, during, after }

    /// Whether a workout comes before work, in the middle of it, or after it.
    static func place(of train: Int, start: Int, end: Int, length: Int) -> Place {
        if train < start { return .before }
        // Back at your desk for an hour or more: a lunchtime workout.
        if train + length <= end - 60 { return .during }
        return .after
    }

    /// What `Setup.plan` and `Setup.apply` need to hear.
    static func answers(_ draft: Draft) -> SetupAnswers {
        var a = draft.details
        let days = draft.finalDays
        let used: [CommuteMode] = days.flatMap { $0.ways }
        a.modes = CommuteMode.allCases.filter { used.contains($0) || (draft.commute && draft.modes.contains($0)) }
        // Setup saves nothing without a way to work, and the original shuttle week would stay.
        if a.modes.isEmpty { a.modes = [.remote] }
        a.workStart = draft.workStart
        a.workEnd = max(draft.workEnd, draft.workStart)
        if !draft.knowsShuttle {
            a.shuttleOut = a.workStart - a.shuttleRide - 10
            a.shuttleHome = a.workEnd
        }
        if let main = trainingDays(in: days).first, let train = main.train {
            a.gym = true
            a.gymMode = main.out ?? .remote
            a.gymHome = main.back ?? .remote
            a.gymLeave = train - a.gymTravel
        }
        a.week = days.map { day in
            if day.train != nil { return "gym" }
            return day.out?.rawValue ?? DayPlanner.off
        }
        return a
    }

    /// Each different training day once, the most common first.
    static func trainingDays(in days: [Day]) -> [Day] {
        var seen: [Day] = []
        for day in days where day.train != nil && !seen.contains(day) { seen.append(day) }
        let counted = seen.enumerated().map { entry in
            (order: entry.offset, day: entry.element, count: days.filter { $0 == entry.element }.count)
        }
        return counted.sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }.map { $0.day }
    }

    /// The routine for one day.
    static func steps(for day: Day, _ a: SetupAnswers) -> [RoutineStep] {
        guard let out = day.out else {
            return day.train.map { [workout(at: $0, a)] } ?? []
        }
        let back = day.back ?? out
        let there = Setup.outbound(out, a)
        let home = Setup.inbound(back, a)
        guard let train = day.train else { return there + [work(a, until: a.workEnd)] + home }

        switch place(of: train, start: a.workStart, end: a.workEnd, length: a.workoutLength) {
        case .before:
            return [workout(at: train, a)] + there + [work(a, until: a.workEnd)] + home
        case .during:
            var afternoon = work(a, until: a.workEnd)
            afternoon.id = "work-2"
            afternoon.time = train + a.workoutLength
            return there + [work(a, until: train), workout(at: train, a), afternoon] + home
        case .after:
            // At home there's no trip to plan: work stops and the workout starts.
            if out == .remote { return [work(a, until: min(a.workEnd, train)), workout(at: train, a)] }
            var b = a
            b.modes = [out]
            b.gym = true
            b.gymMode = out
            b.gymHome = back
            b.gymLeave = max(train - a.gymTravel, a.workStart)
            var steps = Setup.plan(b).routines["gym"] ?? []
            // An evening workout doesn't make the work day longer.
            if let index = steps.firstIndex(where: { $0.id == "work" }) {
                steps[index].endTime = min(steps[index].endTime ?? a.workEnd, a.workEnd)
            }
            return steps
        }
    }

    private static func work(_ a: SetupAnswers, until end: Int) -> RoutineStep {
        RoutineStep(id: "work", title: "Work", kind: .work, timing: .fixed,
                    time: a.workStart, endTime: max(end, a.workStart), isDeparture: false)
    }

    private static func workout(at time: Int, _ a: SetupAnswers) -> RoutineStep {
        RoutineStep(id: "gym", title: "Gym", kind: .gym, timing: .fixed, time: time,
                    duration: a.workoutLength, isDeparture: false)
    }

    /// Moves a routine to new work hours. Shuttles and buses keep their set times; what you time yourself moves.
    static func moved(_ steps: [RoutineStep], start: Int, end: Int) -> [RoutineStep] {
        guard let work = steps.firstIndex(where: { $0.kind == .work }),
              let lastWork = steps.lastIndex(where: { $0.kind == .work }) else { return steps }
        let trainsAfter = steps[(lastWork + 1)...].contains { $0.kind == .gym }
        func follows(_ step: RoutineStep) -> Bool {
            [.drive, .bike, .walk].contains(step.kind) || step.timing == .lastBefore || step.timing == .firstAfter
        }
        var result = steps
        for index in steps.indices {
            if index < work {
                if follows(steps[index]) { result[index].time += start }
                continue
            }
            if index == work { result[index].time += start }
            if index == lastWork, !trainsAfter, let until = steps[index].endTime { result[index].endTime = until + end }
            if index > lastWork, !trainsAfter, follows(steps[index]) { result[index].time += end }
        }
        return result
    }

    // MARK: - The whole week

    static func plan(_ draft: Draft) -> Plan {
        let a = answers(draft)
        let days = draft.finalDays
        var types = draft.saved?.types ?? []
        var routines = draft.saved?.routines ?? [:]
        var week = Array(repeating: DayPlanner.off, count: 7)
        var ids: [Day: String] = [:]
        var taken: Set<String> = []

        if let saved = draft.saved {
            // What you already have is used again, with any changes you made to it.
            for id in saved.week + saved.types.map(\.id) {
                let steps = saved.routines[id] ?? []
                let day = Self.day(from: steps)
                // An evening out isn't a plain ride home, and work hours nobody uses aren't the ones you just gave.
                if steps.contains(where: { $0.kind == .hangout }) || (day.out != nil && saved.workStart == nil) { continue }
                if !day.isOff, ids[day] == nil { ids[day] = id }
            }
            if let start = saved.workStart, let end = saved.workEnd, start != a.workStart || end != a.workEnd {
                for (id, steps) in saved.routines where steps.contains(where: { $0.kind == .work && $0.time == start }) {
                    routines[id] = moved(steps, start: a.workStart - start, end: a.workEnd - end)
                }
            }
            for index in 0..<7 where days[index] == saved.days[index] { taken.insert(saved.week[index]) }
        }
        let plain: [Day] = a.modes.map { Day(out: $0, back: $0) }
        let mixed: [Day] = days.filter { $0.out != nil && $0.train == nil && $0.out != $0.back }
        let wanted: [Day] = plain + trainingDays(in: days) + mixed
        for day in wanted { if let id = ids[day] { taken.insert(id) } }

        let own = routines
        for day in wanted where ids[day] == nil {
            let base = baseID(for: day)
            var id = base
            var number = 2
            while taken.contains(id) {
                id = base + "-\(number)"
                number += 1
            }
            taken.insert(id)
            // This id may have meant another day until now.
            for (old, oldID) in ids where oldID == id { ids[old] = nil }
            ids[day] = id
            routines[id] = draft.saved.flatMap { borrowed(for: day, from: $0, own, a) } ?? steps(for: day, a)
            let info = Self.info(for: day, id: id, a)
            if let index = types.firstIndex(where: { $0.id == id }) { types[index] = info } else { types.append(info) }
        }

        for index in 0..<7 {
            if let saved = draft.saved, days[index] == saved.days[index] {
                week[index] = saved.week[index]
            } else if !days[index].isOff {
                week[index] = ids[days[index]] ?? DayPlanner.off
            }
        }
        let dinner = draft.saved == nil ? dinnerTime(week.compactMap { routines[$0] }) : nil
        return Plan(types: types, routines: routines, week: week, days: days, dinner: dinner)
    }

    /// A new day put together from the ones you have, so it keeps your own rides, timetables and workout.
    /// Nil when there's nothing to go by, or when it comes out as another day than you asked for.
    private static func borrowed(for day: Day, from saved: Saved, _ routines: [String: [RoutineStep]],
                                 _ a: SetupAnswers) -> [RoutineStep]? {
        guard saved.workStart != nil, let out = day.out else { return nil }
        let mix = OneWeekMix(types: saved.types, routines: routines, pattern: saved.week.joined(separator: ","),
                             answers: a, savedModes: a.modes, times: Timetables.times)
        var steps = mix.traveling(out: out, back: day.back ?? out, in: [])
        if let train = day.train { steps = mix.withTraining(train, in: steps) }
        guard Self.day(from: steps) == day, let work = steps.first(where: { $0.kind == .work }),
              work.time == a.workStart else { return nil }
        return steps
    }

    private static func baseID(for day: Day) -> String {
        if day.train != nil { return "gym" }
        let out = (day.out ?? .remote).rawValue
        guard let back = day.back, back != day.out else { return out }
        return out + "-" + back.rawValue
    }

    /// Names for the older look, which still shows kinds of day.
    private static func info(for day: Day, id: String, _ a: SetupAnswers) -> DayTypeInfo {
        let out = day.out ?? .remote
        let back = day.back ?? out
        if day.train != nil {
            if day.out == nil { return DayTypeInfo(id: id, name: "Workout day", short: "Workout", color: .gym) }
            let name = id == "gym" ? "Gym day" : "Gym day, " + word(out).lowercased()
            return DayTypeInfo(id: id, name: name, short: "To gym", color: .gym)
        }
        if out == back {
            var b = a
            b.modes = [out]
            b.gym = false
            b.outing = false
            if var made = Setup.plan(b).dayTypes.first {
                made.id = id
                return made
            }
        }
        return DayTypeInfo(id: id, name: word(out) + " there, " + word(back).lowercased() + " back",
                           short: word(out), color: .commute)
    }

    /// Half past six, or after the latest workout and the ride home, to the next quarter of an hour.
    static func dinnerTime(_ routines: [[RoutineStep]], timesFor: (String) -> [Int] = Timetables.times) -> Int {
        var latest = 0
        for steps in routines {
            let resolved = RoutineResolver.resolve(steps, timesFor: timesFor)
            guard let workout = resolved.first(where: { $0.step.kind == .gym }), workout.start >= 12 * 60 else { continue }
            for step in resolved { latest = max(latest, step.end ?? step.start) }
        }
        let rounded = (latest + 14) / 15 * 15
        return min(max(rounded, Pref.dinnerDefault), 21 * 60)
    }

    // MARK: - Saving

    /// Saves the week and what shows on Today. Nothing is written before this.
    static func apply(_ draft: Draft, defaults: UserDefaults = .standard) {
        let plan = Self.plan(draft)
        let works = plan.days.contains { $0.out != nil }
        // Setup also writes things this version doesn't ask about. Those stay as they were.
        var untouched = [Pref.wake, Pref.bedtime, Pref.windDown, Pref.proteinGoal, Pref.eatOutGoal, Burn.weightKey, SetupGoal.key]
        if !works { untouched.append(Pref.workStart) }
        let before: [(key: String, value: Any?)] = untouched.map { ($0, defaults.object(forKey: $0)) }
        let timetables: [Timetable] = draft.saved == nil ? [] : Timetables.all

        Setup.apply(answers(draft), defaults: defaults)

        for entry in before {
            if let value = entry.value {
                defaults.set(value, forKey: entry.key)
            } else {
                defaults.removeObject(forKey: entry.key)
            }
        }
        if !timetables.isEmpty {
            let known = Set(timetables.map(\.id))
            let used = Set(plan.routines.values.flatMap { $0 }.compactMap { $0.timetableID })
            Timetables.save(timetables + Timetables.all.filter { !known.contains($0.id) && used.contains($0.id) })
        }
        DayTypes.save(plan.types)
        for (id, steps) in plan.routines {
            if let type = DayType(rawValue: id) { Routines.save(steps, for: type) }
        }
        defaults.set(plan.week.joined(separator: ","), forKey: patternKey)
        if let dinner = plan.dinner { defaults.set(dinner, forKey: Pref.dinner) }
        if draft.trainingCount > 0, draft.trainingCount != draft.saved?.trainingDays.count {
            defaults.set(draft.trainingCount, forKey: gymPerWeekKey)
        }
        // `DayMix` remembers how you went home before training moved it; a new week makes that out of date.
        if plan.days != draft.saved?.days { defaults.removeObject(forKey: DayMix.backsKey) }
        // Written straight: `DayMix.setModes` would also move days it reads another way than this does.
        if draft.commute, !draft.modes.isEmpty {
            defaults.set(draft.modes.map { $0.rawValue }.joined(separator: ","), forKey: DayMix.modesKey)
        }
        defaults.set(draft.commute, forKey: OneThing.commuteKey)
        defaults.set(draft.water, forKey: OneThing.waterKey)
        defaults.set(draft.photo, forKey: OneThing.photoKey)
        Pref.bump()
    }

    /// Changes when work starts, in every routine that starts then.
    static func moveWork(from old: Int, to new: Int, defaults: UserDefaults = .standard) {
        for type in DayType.allCases where Routines.isCustomized(type) {
            let steps = Routines.steps(for: type)
            guard steps.contains(where: { $0.kind == .work && $0.time == old }) else { continue }
            Routines.save(moved(steps, start: new - old, end: 0), for: type)
        }
        defaults.set(new, forKey: Pref.workStart)
    }

    // MARK: - The finished day

    struct Line: Identifiable, Equatable {
        var id: String
        var time: Int
        var title: String
        var detail: String = ""
        var kind: OneThing.Kind
        var symbol: String
    }

    /// Tuesday if anything happens on it, else the first day something does.
    static func previewDay(_ days: [Day]) -> Int {
        if days.count > 1, !days[1].isOff { return 1 }
        return days.firstIndex { !$0.isOff } ?? 1
    }

    static func preview(_ steps: [RoutineStep], breakfast: Int, lunch: Int, dinner: Int,
                        timesFor: (String) -> [Int] = Timetables.times) -> [Line] {
        let resolved = RoutineResolver.resolve(steps, timesFor: timesFor)
        let work = resolved.firstIndex { $0.step.kind == .work }
        let workout = resolved.first { $0.step.kind == .gym }
        var lines: [Line] = [
            Line(id: "breakfast", time: breakfast, title: "Breakfast", kind: .meal, symbol: "fork.knife"),
            Line(id: "lunch", time: lunch, title: "Lunch", kind: .meal, symbol: "fork.knife")
        ]
        var dinnerDetail = ""
        if let workout {
            let end = workout.end ?? workout.start
            lines.append(Line(id: "workout", time: workout.start, title: "Workout",
                              detail: end > workout.start ? "\(end - workout.start) minutes" : "",
                              kind: .workout, symbol: "dumbbell.fill"))
            if workout.start >= 12 * 60, end <= dinner { dinnerDetail = "After your workout" }
        }
        lines.append(Line(id: "dinner", time: dinner, title: "Dinner", detail: dinnerDetail, kind: .meal, symbol: "fork.knife"))

        if let work {
            let job = resolved[work]
            // Of a trip with several legs, the first one there and the last one back say the most.
            if let ride = resolved[..<work].first(where: { $0.step.kind.category == .commute }) {
                lines.append(Line(id: "out", time: ride.start, title: ride.step.title,
                                  detail: "At work by " + clock(job.start), kind: .ride, symbol: ride.step.kind.symbol))
            } else {
                let end = resolved.last { $0.step.kind == .work }?.end
                lines.append(Line(id: "work", time: job.start, title: "Work",
                                  detail: end.map { "Until " + clock($0) } ?? "", kind: .work, symbol: "briefcase.fill"))
            }
            if let ride = resolved[(work + 1)...].last(where: { $0.step.kind.category == .commute }) {
                lines.append(Line(id: "home", time: ride.start, title: ride.step.title,
                                  detail: ride.end.map { "Home by " + clock($0) } ?? "", kind: .ride, symbol: ride.step.kind.symbol))
            }
        }
        return sorted(lines)
    }

    /// In order of time; two at the same time keep the order they came in.
    static func sorted(_ lines: [Line]) -> [Line] {
        lines.enumerated()
            .sorted { $0.element.time != $1.element.time ? $0.element.time < $1.element.time : $0.offset < $1.offset }
            .map { $0.element }
    }

    /// The next date that falls on a weekday, today included.
    static func nextDate(on weekday: Int, from now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let index = DayPlanner.patternIndex(forWeekday: calendar.component(.weekday, from: today))
        return calendar.date(byAdding: .day, value: (weekday - index + 7) % 7, to: today) ?? today
    }

    // MARK: - Words

    static func word(_ mode: CommuteMode) -> String {
        switch mode {
        case .drive: return "Drive"
        case .shuttle: return "Shuttle"
        case .train: return "Train"
        case .bus: return "Bus"
        case .bike: return "Bike"
        case .remote: return "Home"
        }
    }

    /// Under the training days.
    static func caption(workouts: Int, dinnerFits: Bool) -> String {
        if workouts == 0 { return "No workouts for now. You can add them any time." }
        let count = workouts == 1 ? "1 workout a week" : "\(workouts) workouts a week"
        return dinnerFits ? count + ", with dinner after each" : count
    }

    private static func clock(_ minutes: Int) -> String { ClockTime(minutes: minutes).label }
}

/// The quiet lines on the Settings page.
enum OneSettingsWords {
    /// "Water", "Water and steps", "Water, steps and sleep".
    static func list(_ words: [String]) -> String {
        guard let last = words.last else { return "" }
        guard words.count > 1 else { return last }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }

    /// What's switched on, in the order of the list on the sheet.
    static func today(_ on: [String]) -> String {
        guard let first = on.first else { return "Food and training only" }
        return ([first] + on.dropFirst().map { $0.lowercased() }).joined(separator: ", ")
    }

    static func training(_ weekdays: [Int]) -> String {
        if weekdays.isEmpty { return "None yet" }
        if weekdays.count == 7 { return "Every day" }
        return list(weekdays.map { String(OneSetup.weekdayNames[$0].prefix(3)) })
    }

    /// "Shuttle and train", from the rides in your week.
    static func commute(_ days: [OneSetup.Day]) -> String {
        let used: [CommuteMode] = days.flatMap { $0.ways }
        let modes = CommuteMode.allCases.filter { $0 != .remote && used.contains($0) }.map { OneSetup.word($0) }
        guard let first = modes.first else { return used.isEmpty ? "No commute" : "You work at home" }
        return list([first] + modes.dropFirst().map { $0.lowercased() })
    }

    static func calendars(showing: Bool, count: Int) -> String {
        guard showing else { return "Off" }
        return count == 0 ? "None picked" : "Showing \(count)"
    }

    static func reminders(on: Int) -> String { on == 0 ? "Off" : "\(on) on" }

    /// How long before you leave: "10 minutes before".
    static func lead(_ minutes: Int) -> String { minutes == 0 ? "Right when it’s time" : "\(minutes) minutes before" }

    /// One tap on − or +, kept in range.
    static func step(_ value: Int, by amount: Int, in range: ClosedRange<Int>) -> Int {
        min(max(value + amount, range.lowerBound), range.upperBound)
    }
}
