import Foundation
import SwiftData

/// Something you have at home: groceries put away, or leftovers from a dish.
@Model
final class FridgeItem {
    var name: String = ""
    var quantity: String = ""
    var placeRaw: String = FridgePlace.fridge.rawValue
    var addedAt: Date = Date()
    /// When to eat it by (nil = keeps, e.g. pantry staples).
    var useBy: Date? = nil
    var isLeftover: Bool = false
    /// For a leftover, what it came from ("Sunday's roast chicken"); otherwise a short note.
    var note: String = ""
    /// How much is left, a `FridgeLevel` raw value. Empty counts as plenty.
    var levelRaw: String = ""
    /// The last time you said it's still there. Nil for things you only bought.
    var checkedAt: Date? = nil

    init(name: String, quantity: String = "", place: FridgePlace = .fridge, isLeftover: Bool = false,
         note: String = "", addedAt: Date = .now, useBy: Date? = nil) {
        self.name = name
        self.quantity = quantity
        self.placeRaw = place.rawValue
        self.isLeftover = isLeftover
        self.note = note
        self.addedAt = addedAt
        self.useBy = useBy ?? Fridge.defaultUseBy(name: name, place: place, isLeftover: isLeftover, from: addedAt)
    }

    var place: FridgePlace {
        get { FridgePlace(rawValue: placeRaw) ?? .fridge }
        set { placeRaw = newValue.rawValue }
    }

    var level: FridgeLevel {
        get { FridgeLevel(rawValue: levelRaw) ?? .plenty }
        set { levelRaw = newValue.rawValue }
    }

    /// An identical item, so Undo can put back one that was deleted.
    func copy() -> FridgeItem {
        let twin = FridgeItem(name: name, quantity: quantity, place: place, isLeftover: isLeftover,
                              note: note, addedAt: addedAt, useBy: useBy)
        // The initializer guesses a date when there is none.
        twin.useBy = useBy
        twin.levelRaw = levelRaw
        twin.checkedAt = checkedAt
        return twin
    }
}

/// Roughly how much is left. "Gone" takes the item out of the kitchen.
enum FridgeLevel: String, CaseIterable, Identifiable {
    case plenty, some, gone
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum FridgePlace: String, CaseIterable, Identifiable {
    case fridge, freezer, pantry
    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .fridge: return "refrigerator.fill"
        case .freezer: return "snowflake"
        case .pantry: return "cabinet.fill"
        }
    }

    /// Where a grocery goes when you put it away, from its store section.
    static func forSection(_ section: String) -> FridgePlace {
        switch section {
        case "Frozen": return .freezer
        case "Pantry": return .pantry
        default: return .fridge
        }
    }
}

/// Rules for the kitchen stock: how long things keep, what to use first, and what's already at home.
enum Fridge {
    enum Status: Int, Comparable {
        case expired = 0, today, soon, fresh, keeps

        static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }

        var label: String? {
            switch self {
            case .expired: return "Past date"
            case .today: return "Use today"
            case .soon: return "Use soon"
            case .fresh, .keeps: return nil
            }
        }
    }

    /// Rough days something keeps, so "use soon" works without typing dates. Nil = keeps (no date).
    static func shelfLifeDays(name: String, place: FridgePlace, isLeftover: Bool) -> Int? {
        let n = name.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { n.contains($0) } }
        switch place {
        case .freezer: return 90
        case .pantry:
            if has(["bread", "tortilla", "bagel"]) { return 6 }
            if has(["banana", "avocado", "tomato"]) { return 5 }
            return nil
        case .fridge:
            if isLeftover { return 4 }
            if has(["ground", "fish", "salmon", "shrimp", "cod", "tuna steak"]) { return 2 }
            if has(["chicken", "beef", "pork", "steak", "turkey", "lamb", "sausage"]) { return 3 }
            if has(["spinach", "lettuce", "greens", "arugula", "basil", "cilantro", "parsley", "herb", "berries",
                    "strawberr", "raspberr", "mushroom", "bean sprout"]) { return 5 }
            if has(["milk", "cream", "tofu"]) { return 7 }
            if has(["yogurt", "egg"]) { return 21 }
            if has(["cheese", "butter"]) { return 28 }
            if has(["carrot", "cabbage", "celery", "apple", "lemon", "lime", "onion", "potato"]) { return 21 }
            return 7
        }
    }

    static func defaultUseBy(name: String, place: FridgePlace, isLeftover: Bool, from date: Date,
                             calendar: Calendar = .current) -> Date? {
        guard let days = shelfLifeDays(name: name, place: place, isLeftover: isLeftover) else { return nil }
        return calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date))
    }

    static func status(useBy: Date?, now: Date = .now, calendar: Calendar = .current) -> Status {
        guard let useBy else { return .keeps }
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: useBy)
        let days = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        if days < 0 { return .expired }
        if days == 0 { return .today }
        if days <= 2 { return .soon }
        return .fresh
    }

    static func status(of item: FridgeItem, now: Date = .now) -> Status {
        status(useBy: item.useBy, now: now)
    }

    /// Most urgent first, then leftovers, then by date and name.
    static func sorted(_ items: [FridgeItem], now: Date = .now) -> [FridgeItem] {
        items.sorted { a, b in
            let sa = status(of: a, now: now), sb = status(of: b, now: now)
            if sa != sb { return sa < sb }
            if a.isLeftover != b.isLeftover { return a.isLeftover }
            let da = a.useBy ?? .distantFuture, db = b.useBy ?? .distantFuture
            if da != db { return da < db }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// One line per item for the AI: "Cooked rice (2 cups) · leftover from Sunday's stir-fry · fridge · use within 1 day".
    static func describe(_ items: [FridgeItem], now: Date = .now, calendar: Calendar = .current) -> String {
        sorted(items, now: now).map { item in
            var parts = [item.quantity.isEmpty ? item.name : "\(item.name) (\(item.quantity))"]
            if item.isLeftover { parts.append(item.note.isEmpty ? "leftover" : "leftover from \(item.note)") }
            parts.append(item.place.rawValue)
            if let useBy = item.useBy {
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                   to: calendar.startOfDay(for: useBy)).day ?? 0
                parts.append(days <= 0 ? "use today" : "use within \(days) day\(days == 1 ? "" : "s")")
            }
            return parts.joined(separator: " · ")
        }.joined(separator: "\n")
    }

    /// A rough name match, so "Chicken thighs" on a shopping list counts as "chicken thighs" at home
    /// and "eggs" matches "Egg".
    static func key(_ name: String) -> String {
        var n = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let word = n
        if word.count > 4, ["oes", "shes", "ches"].contains(where: { word.hasSuffix($0) }) { n.removeLast(2) }
        else if n.hasSuffix("s"), n.count > 3, !n.hasSuffix("ss") { n.removeLast() }
        return n
    }

    static func have(_ name: String, in stock: [String]) -> Bool {
        let k = key(name)
        guard !k.isEmpty else { return false }
        return stock.map(key).contains { s in s == k || (s.count > 3 && k.contains(s)) || (k.count > 3 && s.contains(k)) }
    }

    /// Shopping names you don't already have at home (or on the open list).
    static func toBuy(_ names: [String], stock: [String], alreadyListed: [String] = []) -> [String] {
        var seen = Set<String>()
        return names.filter { name in
            let k = key(name)
            guard !k.isEmpty, !seen.contains(k) else { return false }
            seen.insert(k)
            return !have(name, in: stock) && !have(name, in: alreadyListed)
        }
    }
}
