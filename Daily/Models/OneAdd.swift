import Foundation

/// Reads what you type in the Add sheet ("Chicken bowl and a 20 min run") without any AI.
///
/// The text is split into parts and each part becomes food, training, water or an event. When it isn't
/// sure, a part with a time is an event and a part without one is food.
enum OneAdd {
    struct Food: Equatable {
        var name: String
        var calories: Int? = nil
        var protein: Int? = nil
        var carbs: Int? = nil
        var fat: Int? = nil
    }

    /// What you've saved and logged before.
    struct Known {
        let recipes: [Food]
        let byKey: [String: Food]
        /// Names of the lifting workouts.
        let workouts: [String]
        let nextWorkout: String?

        /// `logged` goes newest first; a recipe wins over something logged with the same name.
        init(recipes: [Food] = [], logged: [Food] = [], workouts: [String] = [], nextWorkout: String? = nil) {
            self.recipes = recipes
            self.workouts = workouts
            self.nextWorkout = nextWorkout
            var found: [String: Food] = [:]
            for food in recipes + logged where found[OneAdd.key(food.name)] == nil {
                found[OneAdd.key(food.name)] = food
            }
            self.byKey = found
        }
    }

    struct Cardio: Equatable {
        /// How the calories are counted.
        enum Effort { case usual, flatWalk, unknown }

        var kind: CardioKind
        var minutes: Int?
        var effort: Effort = .usual
    }

    struct Event: Equatable {
        var start: Date
        var minutes: Int = 60
        var kind: EventKind = .general
        var repeats: EventRepeat = .none
    }

    enum Kind: Equatable {
        /// `at` is set when you said a time that has already passed.
        case food(Food, slot: MealSlot?, at: Date?)
        case cardio(Cardio, at: Date?)
        /// The name of a lifting workout to start.
        case workout(String)
        /// Ounces.
        case water(Int)
        case event(Event)
    }

    struct Part: Identifiable, Equatable {
        let id: Int
        /// The words it came from.
        var raw: String
        var title: String
        var kind: Kind
    }

    // MARK: Reading

    static func parts(_ text: String, known: Known, now: Date, calendar: Calendar = .current) -> [Part] {
        var result: [Part] = []
        for piece in pieces(of: text, known: known, now: now, calendar: calendar) {
            if let part = part(piece, id: result.count, known: known, now: now, calendar: calendar) {
                result.append(part)
            }
        }
        return result
    }

    private static func part(_ piece: String, id: Int, known: Known, now: Date, calendar: Calendar) -> Part? {
        let reading = Reading(piece, now: now, calendar: calendar)
        guard reading.bare.count > 1, !fillers.contains(reading.bare.lowercased()) else { return nil }
        let when = reading.date(now: now, calendar: calendar)
        let isPast = when.map { $0 <= now } ?? false
        // Without a time, or with one that has passed, it's something you did.
        let didIt = when == nil || (isPast && !reading.isOtherDay(now: now, calendar: calendar))

        if didIt, let ounces = ounces(reading.core) {
            return Part(id: id, raw: piece, title: "\(ounces) oz of water", kind: .water(ounces))
        }
        if let cardio = cardio(reading) {
            if didIt { return Part(id: id, raw: piece, title: capital(reading.core), kind: .cardio(cardio, at: when)) }
            return event(reading, id: id, raw: piece, kind: .gym, minutes: 30, now: now, calendar: calendar)
        }
        if let workout = workout(reading.bare, known: known) {
            if when == nil {
                return Part(id: id, raw: piece, title: workout, kind: .workout(workout))
            }
            return event(reading, id: id, raw: piece, kind: .gym, minutes: 60, now: now, calendar: calendar)
        }

        var dish = didIt ? reading.core : reading.bare
        let slot = takeSlot(from: &dish)
        let match = food(named: dish, known: known)
        let isFood = match != nil || slot != nil || soundsLikeFood(dish)
        if when == nil || (didIt && isFood) {
            guard !dish.isEmpty else { return nil }
            let food = match ?? Food(name: capital(dish))
            return Part(id: id, raw: piece, title: food.name, kind: .food(food, slot: slot, at: when))
        }
        return event(reading, id: id, raw: piece, kind: isFood ? .food : eventKind(reading.bare), minutes: 60,
                     now: now, calendar: calendar)
    }

    private static func event(_ reading: Reading, id: Int, raw: String, kind: EventKind, minutes: Int,
                              now: Date, calendar: Calendar) -> Part? {
        guard let start = reading.upcoming(now: now, calendar: calendar) else { return nil }
        let event = Event(start: start, minutes: reading.minutes ?? minutes, kind: kind, repeats: reading.repeats)
        return Part(id: id, raw: raw, title: capital(reading.bare), kind: .event(event))
    }

    // MARK: Splitting

    /// Dishes that aren't two things.
    private static let dishes: Set<String> = [
        "mac and cheese", "macaroni and cheese", "rice and beans", "beans and rice", "peanut butter and jelly",
        "pb and j", "fish and chips", "ham and cheese", "ham and eggs", "bacon and eggs", "steak and eggs",
        "chicken and rice", "salmon and rice", "beef and broccoli", "chips and salsa", "chips and guac",
        "biscuits and gravy", "cheese and crackers", "bread and butter", "spaghetti and meatballs",
        "shrimp and grits", "chicken and waffles", "yogurt and granola", "toast and jam", "milk and cereal",
        "meat and potatoes", "steak and potatoes"
    ]

    private static func pieces(of text: String, known: Known, now: Date, calendar: Calendar) -> [String] {
        var line = plain(text)
        line = replace(#"(?<!\d),|,(?!\d)|[;+\r]|\bthen\b|(?<!\bdr)(?<!\bmr)(?<!\bms)(?<!\bmrs)(?<!\bst)\.(?=\s|$)"#, in: line, with: "\n")
        var result: [String] = []
        for chunk in line.components(separatedBy: "\n") {
            let halves = replace(#"\s+(?:and|&)\s+"#, in: chunk, with: "\n").components(separatedBy: "\n")
            var joined: [String] = []
            for half in halves {
                if let last = joined.last, belong(last, half, known: known, now: now, calendar: calendar) {
                    joined[joined.count - 1] = last + " and " + half
                } else {
                    joined.append(half)
                }
            }
            result += joined
        }
        return result.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// "Mac" and "cheese" are one dish; so are "lunch with Sam" and "Alex at noon" one lunch.
    private static func belong(_ first: String, _ second: String, known: Known, now: Date, calendar: Calendar) -> Bool {
        let a = Reading(first, now: now, calendar: calendar)
        let b = Reading(second, now: now, calendar: calendar)
        var left = a.bare
        var right = b.bare
        _ = takeSlot(from: &left)
        _ = takeSlot(from: &right)
        let name = key(left + " and " + right)
        if dishes.contains(name) || known.byKey[name] != nil { return true }
        guard first.lowercased().contains(" with "), a.hour == nil, b.hour != nil || b.day != nil,
              !right.contains(" "), let initial = right.first else { return false }
        return initial.isUppercase && workout(right, known: known) == nil
    }

    /// The same words, with times and lengths written one way: "p.m." → "pm", "half an hour" → "30 min".
    private static func plain(_ text: String) -> String {
        var line = text
        let numbers: [(String, Int)] = [
            ("forty[ -]five", 45), ("one", 1), ("two", 2), ("three", 3), ("four", 4), ("five", 5), ("ten", 10),
            ("fifteen", 15), ("twenty", 20), ("thirty", 30), ("forty", 40), ("fifty", 50), ("sixty", 60)
        ]
        for number in numbers {
            line = replace(#"\b"# + number.0 + #"(?=[\s-]+(?:minutes?|mins?|hours?|oz|ounces?|glass(?:es)?|cups?|bottles?)\b)"#,
                           in: line, with: String(number.1))
        }
        let swaps: [(String, String)] = [
            (#"(?<![a-z])([ap])\.\s?m\b\.?"#, "$1m"),
            (#"\s*o['’]clock\b"#, ""),
            (#"\bhalf\s+past\s+(\d{1,2})\b"#, "$1:30"),
            (#"\bquarter\s+past\s+(\d{1,2})\b"#, "$1:15"),
            (#"\b(?:a\s+)?half\s+(?:an?\s+)?hour\b"#, "30 min"),
            (#"\ban\s+hour\b"#, "1 hour"),
            (#"\b(\d+)\s+(?:hours?\s+and\s+a\s+half|and\s+a\s+half\s+hours?)\b"#, "$1.5 hours"),
            (#"\b(\d+)\s*(?:hours?|hrs?|h)\s*(?:and\s+)?(\d+)\s*(?:minutes?|mins?|m)\b"#, "$1h $2min")
        ]
        for swap in swaps { line = replace(swap.0, in: line, with: swap.1) }
        return line
    }

    // MARK: Times, days and lengths

    private enum DayPart {
        case morning, afternoon, evening
        var hour: Int {
            switch self {
            case .morning: return 9
            case .afternoon: return 14
            case .evening: return 19
            }
        }
    }

    /// One part with its time, day and length taken out.
    private struct Reading {
        /// Without the time and day: "20 min run".
        var core = ""
        /// Without the length either: "run".
        var bare = ""
        var minutes: Int?
        var day: Date?
        /// "today" says nothing about the time.
        var saysToday = false
        var isWeekday = false
        var hour: Int?
        var minute = 0
        /// You said a.m. or p.m., or it can't be anything else.
        var isSure = false
        var part: DayPart?
        var repeats: EventRepeat = .none

        init(_ piece: String, now: Date, calendar: Calendar) {
            var text = piece
            readRepeat(&text)
            readRange(&text)
            if hour == nil { readClock(&text) }
            readDay(&text, now: now, calendar: calendar)
            readPart(&text)
            core = OneAdd.clean(text)
            readLength(&text)
            bare = OneAdd.clean(text)
        }

        private mutating func readRepeat(_ text: inout String) {
            if OneAdd.take(#"\bevery\s*day\b"#, from: &text) != nil {
                repeats = .daily
            } else if OneAdd.take(#"\bevery\s+weekday\b"#, from: &text) != nil {
                repeats = .weekdays
            } else if OneAdd.take(#"\bevery\s+(?=(?:mon|tues|wednes|thurs|fri|satur|sun)day\b)"#, from: &text) != nil {
                repeats = .weekly
            }
        }

        /// "from 2 to 3:30", "2-3pm".
        private mutating func readRange(_ text: inout String) {
            let pattern = #"(?:(\bfrom|\bat|@)\s*)?\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s*(?:-|–|—|\bto\b|\buntil\b|\btill\b)\s*(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b"#
            guard let found = OneAdd.match(pattern, in: text) else { return }
            let g = found.groups
            // "2-3 eggs" isn't a time.
            guard g[1] != nil || g[3] != nil || g[4] != nil || g[6] != nil || g[7] != nil else { return }
            guard let h1 = Int(g[2] ?? ""), let h2 = Int(g[5] ?? ""), h1 < 24, h2 < 24 else { return }
            let m1 = Int(g[3] ?? "") ?? 0
            let m2 = Int(g[6] ?? "") ?? 0
            guard m1 < 60, m2 < 60 else { return }

            let first = h1 % 12 * 60 + m1
            let last = h2 % 12 * 60 + m2
            var length = (last - first + 720) % 720
            let start: Int? = g[4].flatMap { OneAdd.hour24(h1, $0) }.map { $0 * 60 + m1 }
            let end: Int? = g[7].flatMap { OneAdd.hour24(h2, $0) }.map { $0 * 60 + m2 }
            if let start, let end { length = (end - start + 1440) % 1440 }

            if let start {
                hour = start / 60
                isSure = true
            } else if let end {
                hour = (end - length + 1440) % 1440 / 60
                isSure = true
            } else {
                hour = h1
                isSure = h1 > 12 || h1 == 0
            }
            minute = m1
            if length > 0 { minutes = length }
            text.replaceSubrange(found.range, with: " ")
        }

        private mutating func readClock(_ text: inout String) {
            let before = #"(?:\bat\s+|\bby\s+|\baround\s+|@\s*)"#
            if OneAdd.take(#"\b(?:at\s+)?noon\b"#, from: &text) != nil {
                hour = 12
                isSure = true
                return
            }
            if OneAdd.take(#"\b(?:at\s+)?midnight\b"#, from: &text) != nil {
                hour = 0
                isSure = true
                return
            }
            if let found = OneAdd.match(before + #"?\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b"#, in: text),
               let h = Int(found.groups[1] ?? ""), let sure = OneAdd.hour24(h, found.groups[3] ?? "") {
                keep(sure, Int(found.groups[2] ?? "") ?? 0, sure: true, found.range, &text)
            } else if let found = OneAdd.match(before + #"?\b(\d{1,2}):(\d{2})\b"#, in: text), let h = Int(found.groups[1] ?? "") {
                keep(h, Int(found.groups[2] ?? "") ?? 0, sure: h > 12 || h == 0, found.range, &text)
            } else if let found = OneAdd.match(before + #"(\d{1,2})\b(?!\s*(?:min|hour|hr|oz|%|°|mph))"#, in: text),
                      let h = Int(found.groups[1] ?? "") {
                keep(h, 0, sure: h > 12 || h == 0, found.range, &text)
            }
        }

        private mutating func keep(_ h: Int, _ m: Int, sure: Bool, _ range: Range<String.Index>, _ text: inout String) {
            guard h < 24, m < 60 else { return }
            hour = h
            minute = m
            isSure = sure
            text.replaceSubrange(range, with: " ")
        }

        private mutating func readDay(_ text: inout String, now: Date, calendar: Calendar) {
            let today = calendar.startOfDay(for: now)
            if OneAdd.take(#"\btonight\b"#, from: &text) != nil {
                day = today
                part = .evening
                return
            }
            if OneAdd.take(#"\btoday\b"#, from: &text) != nil {
                day = today
                saysToday = true
                return
            }
            if OneAdd.take(#"\b(?:tomorrow|tmrw)\b"#, from: &text) != nil {
                day = calendar.date(byAdding: .day, value: 1, to: today)
                return
            }
            let long = #"\b(?:on\s+|this\s+)?(next\s+)?(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b"#
            // "Sat" and "sun" are words too, so the short names only count next to a time.
            let short = #"\b(?:on\s+|this\s+)?(next\s+)?(mon|tues?|wed|thu(?:rs?)?|fri|sat|sun)\b"#
            var named = OneAdd.match(long, in: text)
            if named == nil, hour != nil { named = OneAdd.match(short, in: text) }
            if let found = named, let target = OneAdd.weekday(found.groups[2] ?? "") {
                day = OneAdd.coming(target, isNext: found.groups[1] != nil, today: today, calendar: calendar)
                isWeekday = true
                text.replaceSubrange(found.range, with: " ")
                return
            }
            let months = #"\b(?:on\s+)?(january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sept|sep|october|oct|november|nov|december|dec)\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b"#
            if let found = OneAdd.match(months, in: text), let number = Int(found.groups[2] ?? ""),
               let date = OneAdd.date(month: found.groups[1] ?? "", day: number, today: today, calendar: calendar) {
                day = date
                text.replaceSubrange(found.range, with: " ")
            }
        }

        /// "tomorrow morning", "at 8 in the evening", "this morning".
        private mutating func readPart(_ text: inout String) {
            let said = hour != nil || (day != nil && !saysToday)
            let pattern = said ? #"\b(?:in\s+the\s+|this\s+|at\s+)?(morning|afternoon|evening|night)\b"#
                               : #"\bthis\s+(morning|afternoon|evening)\b"#
            guard let found = OneAdd.take(pattern, from: &text), said else { return }
            switch (found.groups[1] ?? "").lowercased() {
            case "morning": part = .morning
            case "afternoon": part = .afternoon
            default: part = .evening
            }
        }

        private mutating func readLength(_ text: inout String) {
            if let found = OneAdd.take(#"(?:\bfor\s+)?\b(\d+)h (\d+)min\b"#, from: &text) {
                minutes = (Int(found.groups[1] ?? "") ?? 0) * 60 + (Int(found.groups[2] ?? "") ?? 0)
            } else if let found = OneAdd.take(#"(?:\bfor\s+)?\b(\d+(?:\.\d+)?)\s*-?\s*(hours?|hrs?|h|minutes?|mins?)\b"#, from: &text) {
                let amount = Double(found.groups[1] ?? "") ?? 0
                let isHours = (found.groups[2] ?? "").lowercased().hasPrefix("h")
                let total = Int((min(amount, 1440) * (isHours ? 60 : 1)).rounded())
                if total > 0 { minutes = min(total, 1440) }
            }
        }

        /// 24-hour time. 1 to 6 are in the afternoon; 7 to 11 are the next one still ahead today.
        private func clock(now: Date, calendar: Calendar, ahead: Bool) -> Int? {
            guard let hour else {
                guard day != nil, !saysToday else { return nil }
                if let part { return part.hour }
                return OneAdd.words(bare).contains { OneAdd.eveningWords.contains($0) } ? 19 : 9
            }
            if isSure { return hour }
            switch part {
            case .morning: return hour % 12
            case .afternoon, .evening: return hour % 12 + 12
            case nil: break
            }
            if hour == 12 || hour <= 6 { return hour % 12 + 12 }
            let words = OneAdd.words(bare)
            if words.contains(where: { OneAdd.eveningWords.contains($0) }) { return hour + 12 }
            if words.contains("breakfast") { return hour }
            let today = calendar.startOfDay(for: now)
            guard day == nil || day == today else { return hour }
            let minutesNow = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
            if hour * 60 + minute > minutesNow { return hour }
            if (hour + 12) * 60 + minute > minutesNow { return hour + 12 }
            // Both have passed: tomorrow morning for a plan, this evening for something you did.
            return ahead && day == nil ? hour : hour + 12
        }

        private func on(_ base: Date, _ hour: Int, _ calendar: Calendar) -> Date? {
            calendar.date(bySettingHour: hour, minute: self.hour == nil ? 0 : minute, second: 0, of: base)
        }

        /// The time you said, even if it has passed.
        func date(now: Date, calendar: Calendar) -> Date? {
            guard let said = clock(now: now, calendar: calendar, ahead: false) else { return nil }
            return on(day ?? calendar.startOfDay(for: now), said, calendar)
        }

        /// The same, moved to the next one if it has passed and you didn't say which day.
        func upcoming(now: Date, calendar: Calendar) -> Date? {
            guard let said = clock(now: now, calendar: calendar, ahead: true),
                  let start = on(day ?? calendar.startOfDay(for: now), said, calendar) else { return nil }
            guard start <= now, day == nil || isWeekday else { return start }
            return calendar.date(byAdding: .day, value: isWeekday ? 7 : 1, to: start)
        }

        func isOtherDay(now: Date, calendar: Calendar) -> Bool {
            guard let day else { return false }
            return isWeekday || !calendar.isDate(day, inSameDayAs: now)
        }
    }

    private static func hour24(_ hour: Int, _ half: String) -> Int? {
        guard (1...12).contains(hour) else { return nil }
        return hour % 12 + (half.lowercased() == "pm" ? 12 : 0)
    }

    /// 1 is Sunday, like `Calendar`.
    private static func weekday(_ name: String) -> Int? {
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        return names.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
    }

    /// The next such day, today included. "Next Thursday" is the one in the week after this one.
    private static func coming(_ target: Int, isNext: Bool, today: Date, calendar: Calendar) -> Date? {
        let current = calendar.component(.weekday, from: today)
        var ahead = (target - current + 7) % 7
        let isThisWeek = (target + 5) % 7 >= (current + 5) % 7
        if isNext, isThisWeek { ahead += 7 }
        return calendar.date(byAdding: .day, value: ahead, to: today)
    }

    private static func date(month: String, day: Int, today: Date, calendar: Calendar) -> Date? {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let index = names.firstIndex(of: String(month.lowercased().prefix(3))) else { return nil }
        let year = calendar.component(.year, from: today)
        for candidate in [year, year + 1] {
            guard let date = calendar.date(from: DateComponents(year: candidate, month: index + 1, day: day)),
                  calendar.component(.day, from: date) == day else { continue }
            if date >= today { return date }
        }
        return nil
    }

    // MARK: What it is

    private static let fillers: Set<String> = [
        "a", "an", "and", "the", "i", "some", "my", "at", "for", "on", "to", "had", "ate", "add", "log", "with"
    ]

    private static let eveningWords: Set<String> = ["dinner", "drinks", "movie", "concert", "party", "show", "bar", "game"]

    private static let foodWords: Set<String> = [
        "breakfast", "lunch", "dinner", "brunch", "snack", "coffee", "tea", "drinks", "chicken", "beef", "steak", "pork",
        "turkey", "ham", "bacon", "salmon", "tuna", "fish", "shrimp", "tofu", "egg", "eggs", "omelet", "rice", "pasta",
        "spaghetti", "noodles", "ramen", "pho", "sushi", "pizza", "burger", "fries", "sandwich", "wrap", "salad", "soup",
        "chili", "stew", "curry", "bowl", "burrito", "taco", "tacos", "quesadilla", "yogurt", "oatmeal", "cereal",
        "granola", "toast", "bagel", "pancakes", "waffles", "cheese", "banana", "apple", "fruit", "berries", "nuts",
        "smoothie", "shake", "protein", "cookie", "cookies", "chocolate", "cake", "beans", "lentils", "potatoes"
    ]

    private static func soundsLikeFood(_ text: String) -> Bool { words(text).contains { foodWords.contains($0) } }

    private static func eventKind(_ text: String) -> EventKind {
        let all = Set(words(text))
        let training: Set<String> = ["gym", "workout", "training", "yoga", "pilates", "run", "swim", "climbing", "tennis", "soccer"]
        let travel: Set<String> = ["flight", "airport", "drive", "uber", "train"]
        if all.contains("errands") || all.contains("errand") { return .general }
        if !all.isDisjoint(with: training) { return .gym }
        if !all.isDisjoint(with: travel) { return .commute }
        return .general
    }

    /// A saved recipe, something you logged before, or the one recipe that has all of these words.
    private static func food(named name: String, known: Known) -> Food? {
        if let exact = known.byKey[key(name)] { return exact }
        let wanted = Set(words(name))
        guard wanted.count > 1 else { return nil }
        let close = known.recipes.filter { wanted.isSubset(of: Set(words($0.name))) }
        return close.count == 1 ? close.first : nil
    }

    private static func takeSlot(from text: inout String) -> MealSlot? {
        var found = take(#"^\s*(breakfast|lunch|dinner|snack)\s*[–:-]\s*"#, from: &text)
        if found == nil {
            found = take(#"\s+(?:for|as)\s+(?:a\s+|an\s+|my\s+)?(breakfast|lunch|dinner|snack)\b"#, from: &text)
        }
        guard let name = found?.groups[1] else { return nil }
        text = clean(text)
        return MealSlot(rawValue: name.lowercased())
    }

    private static func workout(_ text: String, known: Known) -> String? {
        let name = workoutKey(text)
        if let match = known.workouts.first(where: { workoutKey($0) == name }) { return match }
        return ["workout", "gym", "lift", "lifting", "training", "weight"].contains(name) ? known.nextWorkout : nil
    }

    /// "Start chest day" and "Chest" are the same workout, and so are "leg day" and "Legs".
    private static func workoutKey(_ text: String) -> String {
        var name = key(text)
        name = replace(#"^(?:start|hit|train)\s+"#, in: name, with: "")
        name = replace(#"\s+(?:day|workout|session)$"#, in: name, with: "")
        return name.count > 2 && name.hasSuffix("s") ? String(name.dropLast()) : name
    }

    private static let cardioWords: [String: (kind: CardioKind, effort: Cardio.Effort)] = [
        "run": (.run, .usual), "running": (.run, .usual), "ran": (.run, .usual), "jog": (.run, .usual), "jogging": (.run, .usual),
        "walk": (.inclineWalk, .flatWalk), "walking": (.inclineWalk, .flatWalk), "walked": (.inclineWalk, .flatWalk),
        "hike": (.inclineWalk, .usual), "hiking": (.inclineWalk, .usual),
        "bike": (.bike, .usual), "biking": (.bike, .usual), "cycling": (.bike, .usual), "spin": (.bike, .usual), "peloton": (.bike, .usual),
        "rowing": (.row, .usual), "rower": (.row, .usual),
        "stairs": (.stairs, .usual), "stairmaster": (.stairs, .usual), "elliptical": (.elliptical, .usual),
        "cardio": (.other, .usual), "swim": (.other, .usual), "swimming": (.other, .usual), "hiit": (.other, .usual),
        "basketball": (.other, .usual), "soccer": (.other, .usual), "tennis": (.other, .usual), "climbing": (.other, .usual),
        "yoga": (.other, .unknown), "pilates": (.other, .unknown), "stretching": (.other, .unknown), "treadmill": (.other, .unknown)
    ]

    /// Words that can sit next to a kind of cardio without changing it.
    private static let cardioExtras: Set<String> = [
        "morning", "evening", "afternoon", "night", "lunch", "easy", "quick", "short", "long", "slow", "fast", "hard", "light",
        "incline", "hill", "outdoor", "outside", "indoor", "session", "class", "workout", "ride", "machine", "on", "in", "of",
        "the", "a", "treadmill", "recovery", "tempo", "went", "for", "start"
    ]

    /// "20 min run" and "5k run", but not "run errands".
    private static func cardio(_ reading: Reading) -> Cardio? {
        let text = replace(#"\b\d+(?:\.\d+)?\s*(?:miles?|mi|km|k)\b"#, in: reading.bare, with: " ")
        let all = words(text)
        let main = all.filter { !cardioExtras.contains($0) }
        guard main.count <= 1, let word = main.first ?? all.first(where: { $0 == "treadmill" }),
              let found = cardioWords[word] else { return nil }
        let isHill = found.effort == .flatWalk && (all.contains("incline") || all.contains("hill"))
        return Cardio(kind: found.kind, minutes: reading.minutes, effort: isHill ? .usual : found.effort)
    }

    /// "16 oz water", "2 glasses of water", "water".
    private static func ounces(_ text: String) -> Int? {
        let unit = #"(oz|ounces?|ml|l|liters?|litres?|cups?|glass(?:es)?|bottles?)"#
        guard let found = match(#"^(?:(\d+(?:\.\d+)?)?\s*"# + unit + #"\s*(?:of\s+)?)?(?:cold\s+|sparkling\s+)?water$"#, in: text)
        else { return nil }
        guard let said = found.groups[2]?.lowercased() else { return 8 }
        let amount = min(Double(found.groups[1] ?? "") ?? 1, 5000)
        let size: Double
        if said.hasPrefix("o") {
            size = 1
        } else if said == "ml" {
            size = 1 / 29.5735
        } else if said.hasPrefix("l") {
            size = 33.814
        } else if said.hasPrefix("b") {
            size = 16
        } else {
            size = 8
        }
        return min(max(Int((amount * size).rounded()), 1), 300)
    }

    // MARK: Logging it

    /// The meal a dish counts as: the one you said, the one you planned it for, else the time of day.
    /// `planned` holds today's planned dishes that aren't logged yet.
    static func slot(said: MealSlot?, dish: String, at date: Date, planned: [MealSlot: String]) -> MealSlot {
        if let said { return said }
        let name = key(dish)
        let match = MealSlot.allCases.first { slot in
            guard let title = planned[slot] else { return false }
            return key(title) == name
        }
        return match ?? MealSlot.suggested(at: date)
    }

    /// Calories for cardio the app's own estimate doesn't fit: a flat walk, and things like yoga that it
    /// has no number for (0, not a guess). Nil leaves the usual estimate.
    static func calories(_ cardio: Cardio, bodyLb: Double) -> Int? {
        switch cardio.effort {
        case .usual: return nil
        case .unknown: return 0
        case .flatWalk:
            let stage = TreadmillStage(seconds: Double((cardio.minutes ?? 0) * 60), mph: 3, incline: 0)
            return Int(Treadmill.kcal(stage, kind: .inclineWalk, bodyLb: bodyLb).rounded())
        }
    }

    // MARK: Words on the cards

    static func detail(_ part: Part, now: Date, calendar: Calendar = .current) -> String {
        switch part.kind {
        case .food(let food, let slot, let date):
            var text = "Food"
            if let slot { text += " for " + slot.title.lowercased() }
            if let date { text += " at " + date.formatted(date: .omitted, time: .shortened) }
            if let protein = food.protein { text += ", about \(protein) g protein" }
            return text
        case .cardio(let cardio, let date):
            guard let minutes = cardio.minutes else { return "Training. Say how long to count the time" }
            let time = date.map { " at " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
            return "Training" + time + ", " + OneDayList.length(minutes)
        case .workout: return "Starts your workout"
        case .water: return "Water"
        case .event(let event):
            var text = dayName(event.start, now: now, calendar: calendar)
            text += " at " + event.start.formatted(date: .omitted, time: .shortened)
            text += ", " + OneDayList.length(event.minutes)
            if event.repeats != .none { text += ", " + event.repeats.title.lowercased() }
            return text
        }
    }

    /// "Today", "Tomorrow", "Thursday", or "Fri, Jan 23" from a week on.
    static func dayName(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default: return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }

    // MARK: Text

    /// Lowercase words with single spaces, for comparing names.
    static func key(_ name: String) -> String {
        words(name.replacingOccurrences(of: "&", with: " and ")).joined(separator: " ")
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func capital(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// Drops the small words around the name: "I had a chicken bowl" → "chicken bowl".
    private static func clean(_ text: String) -> String {
        var line = text
        while true {
            let before = line
            line = replace(#"\s+"#, in: line, with: " ")
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-–—!?\"\n"))
            line = replace(#"^(?:and|also|plus|just|i|i['’]ve|we|had|have|ate|eat|drank|drink|got|get|log|add|did|do|go|went|a|an|some|my|for|to)\s+"#, in: line, with: "")
            line = replace(#"\s+(?:and|at|on|for|from|by|to|with|the|a|an|in|this|next)$"#, in: line, with: "")
            if line == before { return line }
        }
    }

    private struct Match {
        var range: Range<String.Index>
        /// Group 0 is the whole match.
        var groups: [String?]
    }

    private static func match(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let found = regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)),
              let range = Range(found.range, in: text) else { return nil }
        var groups: [String?] = []
        for index in 0..<found.numberOfRanges {
            let part = found.range(at: index)
            if part.location != NSNotFound, let slice = Range(part, in: text) {
                groups.append(String(text[slice]))
            } else {
                groups.append(nil)
            }
        }
        return Match(range: range, groups: groups)
    }

    /// Finds a pattern and takes it out of the text.
    private static func take(_ pattern: String, from text: inout String) -> Match? {
        guard let found = match(pattern, in: text) else { return nil }
        text.replaceSubrange(found.range, with: " ")
        return found
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        text.replacingOccurrences(of: pattern, with: template, options: [.regularExpression, .caseInsensitive])
    }
}
