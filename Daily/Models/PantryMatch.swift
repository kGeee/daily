import Foundation
import SwiftData

/// What the kitchen and the list say about one ingredient of a recipe.
enum PantryMatch {
    enum State: Equatable {
        /// At home, with a few words on it: "Bought Sunday", "Plenty at home".
        case have(String)
        case onList
        case missing
    }

    /// Nobody writes these on a kitchen list, so they never count as missing or used up.
    private static let basics: Set<String> = [
        "salt", "kosher salt", "sea salt", "pepper", "black pepper", "ground black pepper", "salt and pepper",
        "salt & pepper", "water", "oil", "olive oil", "vegetable oil", "cooking spray"
    ]

    static func isBasic(_ name: String) -> Bool { basics.contains(name.lowercased()) }

    static func state(of line: String, stock: [FridgeItem], groceries: [GroceryItem], now: Date = .now) -> State {
        let name = MealSwap.core(line)
        if let item = matches(name, in: stock, now: now).first(where: { Fridge.status(of: $0, now: now) != .expired }) {
            return .have(words(for: item, now: now))
        }
        if Fridge.have(name, in: groceries.filter { !$0.isDone }.map(\.name)) { return .onList }
        return isBasic(name) ? .have("You likely have it") : .missing
    }

    /// How the note reads after cooking: "some used in turkey chili".
    static let usedPrefix = "some used in "

    /// Cooking a recipe takes its ingredients down a step in the kitchen. Returns the way back.
    static func cooked(_ recipe: Recipe, stock: [FridgeItem], context: ModelContext) -> () -> Void {
        var before: [(item: FridgeItem, level: String, note: String)] = []
        for line in recipe.ingredients {
            let name = MealSwap.core(line)
            guard !name.isEmpty, !isBasic(name) else { continue }
            let found = matches(name, in: stock)
            guard let item = found.first(where: { Fridge.status(of: $0) != .expired }) ?? found.first,
                  item.level == .plenty else { continue }
            before.append((item: item, level: item.levelRaw, note: item.note))
            item.level = .some
            item.note = usedPrefix + mid(recipe.name)
        }
        return {
            for old in before where isAlive(old.item) {
                old.item.levelRaw = old.level
                old.item.note = old.note
            }
        }
    }

    /// Puts what's missing on the shopping list. Returns how many were added.
    @discardableResult
    static func addMissing(_ recipe: Recipe, stock: [FridgeItem], groceries: [GroceryItem], context: ModelContext) -> Int {
        let wanted = needs(of: [(lines: recipe.ingredients, dishes: [])])
        let atHome = stock.filter { !$0.isLeftover && Fridge.status(of: $0) != .expired }.map(\.name)
        let listed = groceries.filter { !$0.isDone }.map(\.name)
        let names = Fridge.toBuy(wanted.map(\.name), stock: atHome, alreadyListed: listed)
        return add(wanted.filter { names.contains($0.name) }, context: context).count
    }

    // MARK: Finding things at home

    /// Kitchen items an ingredient could mean, the ones to use first at the front. The same name beats a
    /// rough match, and leftovers never count as an ingredient.
    static func matches(_ name: String, in stock: [FridgeItem], now: Date = .now) -> [FridgeItem] {
        let raw = stock.filter { !$0.isLeftover }
        let key = Fridge.key(name)
        let same = raw.filter { Fridge.key($0.name) == key }
        let found = same.isEmpty ? raw.filter { Fridge.have(name, in: [$0.name]) } : same
        // Sorting reads the calendar a lot, and this runs for every ingredient of every recipe.
        return found.count > 1 ? Fridge.sorted(found, now: now) : found
    }

    /// False once a model was deleted, so Undo never touches one that's gone.
    static func isAlive<Model: PersistentModel>(_ model: Model) -> Bool {
        !model.isDeleted && model.modelContext != nil
    }

    // MARK: Words

    /// "Use it soon", "Some at home", "Bought Sunday", "Plenty at home".
    static func words(for item: FridgeItem, now: Date = .now) -> String {
        switch Fridge.status(of: item, now: now) {
        case .expired: return "Past its date"
        case .today: return "Use it today"
        case .soon: return "Use it soon"
        case .fresh, .keeps: break
        }
        if item.level == .some { return "Some at home" }
        if item.useBy != nil, item.checkedAt == nil, days(from: item.addedAt, to: now) < 7 { return seen(item, now: now) }
        return "Plenty at home"
    }

    /// "Bought Saturday", "Checked 8 days ago", "Cooked Sunday".
    static func seen(_ item: FridgeItem, now: Date = .now) -> String {
        if item.isLeftover { return "Cooked " + ago(item.addedAt, now: now) }
        if let checked = item.checkedAt, checked >= item.addedAt { return "Checked " + ago(checked, now: now) }
        return "Bought " + ago(item.addedAt, now: now)
    }

    /// The quiet line under an item in the kitchen: "Bought 8 days ago, use it soon".
    static func detail(_ item: FridgeItem, now: Date = .now) -> String {
        var parts = [seen(item, now: now)]
        if item.isLeftover, !item.quantity.isEmpty { parts.append(item.quantity) }
        if !item.isLeftover, !item.note.isEmpty { parts.append(mid(item.note)) }
        if let useBy = item.useBy {
            let left = days(from: now, to: useBy)
            if left < 0 {
                parts.append("past its date")
            } else if left == 0 {
                parts.append("use it today")
            } else if left == 1 {
                parts.append("use it by tomorrow")
            } else if left == 2 {
                parts.append("use it soon")
            }
        }
        return parts.joined(separator: ", ")
    }

    /// Why something was left off the list: "Plenty, checked 8 days ago", "Bought Saturday", "Some left".
    static func haveLine(_ have: Have, now: Date = .now) -> String {
        let item = have.item
        if Fridge.key(item.name) != Fridge.key(have.need.name) { return item.name + ", " + mid(seen(item, now: now)) }
        if item.level == .some { return "Some left" }
        return item.useBy == nil ? "Plenty, " + mid(seen(item, now: now)) : seen(item, now: now)
    }

    /// "today", "yesterday", "Saturday", "9 days ago", "3 weeks ago", "in November".
    static func ago(_ date: Date, now: Date = .now) -> String {
        let count = days(from: date, to: now)
        if count <= 0 { return "today" }
        if count == 1 { return "yesterday" }
        if count < 7 { return date.formatted(.dateTime.weekday(.wide)) }
        if count < 14 { return "\(count) days ago" }
        if count < 60 { return "\(count / 7) weeks ago" }
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: now)
        let month = date.formatted(.dateTime.month(.wide))
        return "in " + month + (sameYear ? "" : " \(cal.component(.year, from: date))")
    }

    static func days(from start: Date, to end: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: end)).day ?? 0
    }

    /// A name inside a sentence: "Turkey chili" → "turkey chili", but "BBQ ribs" stays.
    static func mid(_ text: String) -> String {
        let start = Array(text.prefix(2))
        guard let first = start.first else { return text }
        if start.count > 1, start[1].isUppercase { return text }
        return String(first).lowercased() + String(text.dropFirst())
    }

    /// "Mon", "Mon and Wed", "Mon, Wed and Fri".
    static func list(_ words: [String]) -> String {
        guard let last = words.last, words.count > 1 else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }

    // MARK: What the dishes need

    /// One thing to have for the dishes you planned, with the amounts added up.
    struct Need: Equatable, Identifiable {
        var name: String
        var quantity: String
        var section: String
        /// The planned meals it's for, in order.
        var dishes: [OnePlan.Dish] = []
        var id: String { Fridge.key(name) }
    }

    /// "1 1/2 cups rice, rinsed" → "Rice", "1 1/2 cups".
    static func entry(_ line: String) -> (name: String, quantity: String) {
        let core = MealSwap.core(line)
        let head = line.split(whereSeparator: { $0 == "," || $0 == "(" }).first.map(String.init) ?? line
        let words = head.split(separator: " ").map(String.init)
        let kept = core.split(separator: " ").count
        var amount = Array(words.prefix(max(words.count - kept, 0)))
        if amount.last?.lowercased() == "of" { amount.removeLast() }
        return (name: core.prefix(1).uppercased() + String(core.dropFirst()), quantity: amount.joined(separator: " "))
    }

    /// The store section, without `GroceryParser` finding "ice" in "rice" or "juice".
    static func section(for name: String) -> String {
        let guess = GroceryParser.section(for: name)
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        guard guess == "Frozen", !words.contains("frozen"), !words.contains("ice") else { return guess }
        return GroceryParser.section(for: name.lowercased().replacingOccurrences(of: "ice", with: ""))
    }

    /// Every ingredient once, in the order the recipes name them. Pantry basics are left out.
    static func needs(of recipes: [(lines: [String], dishes: [OnePlan.Dish])]) -> [Need] {
        var order: [String] = []
        var found: [String: Need] = [:]
        var amounts: [String: [String]] = [:]
        for recipe in recipes {
            for line in recipe.lines {
                let parsed = entry(line)
                let key = Fridge.key(parsed.name)
                guard !key.isEmpty, !isBasic(parsed.name) else { continue }
                if found[key] == nil {
                    order.append(key)
                    found[key] = Need(name: parsed.name, quantity: "", section: section(for: parsed.name))
                }
                amounts[key, default: []].append(parsed.quantity)
                for dish in recipe.dishes where found[key]?.dishes.contains(dish) == false {
                    found[key]?.dishes.append(dish)
                }
            }
        }
        return order.compactMap { key -> Need? in
            guard var need = found[key] else { return nil }
            need.quantity = total(amounts[key] ?? [])
            need.dishes.sort { $0.day < $1.day }
            return need
        }
    }

    /// Adds up amounts in the same unit: "1 lb" and "2 lb" is "3 lb", "1 can" and "2 cups" is "1 can + 2 cups".
    static func total(_ amounts: [String]) -> String {
        let given = amounts.filter { !$0.isEmpty }
        guard given.count > 1 else { return given.first ?? "" }
        var order: [String] = []
        var sums: [String: Double] = [:]
        var units: [String: String] = [:]
        var rest: [String] = []
        for amount in given {
            guard let parsed = measure(amount) else {
                if !rest.contains(amount) { rest.append(amount) }
                continue
            }
            let key = Fridge.key(parsed.unit)
            if sums[key] == nil { order.append(key) }
            sums[key, default: 0] += parsed.number
            // Keep the longer spelling, so 1 cup and 2 cups is 3 cups.
            if parsed.unit.count >= (units[key]?.count ?? 0) { units[key] = parsed.unit }
        }
        let summed = order.map { key -> String in
            let number = sums[key] ?? 0
            let unit = plural(units[key] ?? "", number)
            return unit.isEmpty ? format(number) : format(number) + " " + unit
        }
        return (summed + rest).joined(separator: " + ")
    }

    private static func plural(_ unit: String, _ number: Double) -> String {
        guard number > 1 else { return unit }
        let counted = ["cup", "can", "clove", "head", "bag", "jar", "pack", "slice", "handful", "pound", "ounce",
                       "tablespoon", "teaspoon"]
        if counted.contains(unit.lowercased()) { return unit + "s" }
        return ["bunch", "box", "pinch"].contains(unit.lowercased()) ? unit + "es" : unit
    }

    /// "1 1/2 cups" → 1.5 and "cups". Nil when it doesn't start with a number ("a handful", "2-3").
    private static func measure(_ amount: String) -> (number: Double, unit: String)? {
        var sum: Double = 0
        var words = amount.split(separator: " ").map(String.init)
        var found = false
        while let first = words.first, let more = number(in: first) {
            sum += more
            found = true
            words.removeFirst()
        }
        return found ? (number: sum, unit: words.joined(separator: " ")) : nil
    }

    private static func number(in word: String) -> Double? {
        let parts = word.split(separator: "/").map(String.init)
        if parts.count == 2, let top = Double(parts[0]), let bottom = Double(parts[1]), bottom > 0 { return top / bottom }
        return Double(word)
    }

    private static func format(_ number: Double) -> String {
        if number == number.rounded() { return String(Int(number)) }
        var text = String(format: "%.2f", number)
        while text.hasSuffix("0") || text.hasSuffix(".") {
            let ended = text.removeLast() == "."
            if ended { break }
        }
        return text
    }

    // MARK: Before you shop

    /// Something at home that covers what a dish needs, so it stays off the list.
    struct Have: Identifiable {
        var need: Need
        var item: FridgeItem
        var id: String { need.id }
    }

    /// A question to answer before you shop.
    struct Check: Identifiable {
        var name: String
        var why: String
        var question: String
        var doubt: Doubt
        var item: FridgeItem
        /// Already on the list.
        var grocery: GroceryItem?
        /// What your dishes need it for.
        var need: Need?
        var id: ObjectIdentifier { ObjectIdentifier(item) }
    }

    struct Shopping {
        var checks: [Check] = []
        var have: [Have] = []
        var missing: [Need] = []
    }

    /// Why the kitchen can't be sure you still have something.
    enum Doubt: Equatable {
        /// Past its date by the day you need it.
        case old
        /// Only some is left.
        case low
        /// Keeps for ages, and nobody looked for a month.
        case forgotten
    }

    static func doubt(_ item: FridgeItem, neededOn day: Date?, now: Date = .now) -> Doubt? {
        let needed = max(day ?? now, now)
        if let useBy = item.useBy, days(from: useBy, to: needed) > 0 { return .old }
        if item.level == .some { return .low }
        let looked = max(item.checkedAt ?? item.addedAt, item.addedAt)
        return item.useBy == nil && days(from: looked, to: now) >= 30 ? .forgotten : nil
    }

    /// You answered for this item in the last two days, or since it went on the list.
    private static func isSettled(_ item: FridgeItem, listed: Date?, now: Date) -> Bool {
        guard let checked = item.checkedAt else { return false }
        if let listed, checked >= listed { return true }
        return now.timeIntervalSince(checked) < 48 * 3600
    }

    /// Compares what your dishes need and what's on the list with the kitchen.
    static func shop(needs: [Need], groceries: [GroceryItem], stock: [FridgeItem], now: Date = .now) -> Shopping {
        var result = Shopping()
        var asked = Set<ObjectIdentifier>()
        // More than a week past its date is not worth asking about.
        let worth = stock.filter { $0.useBy.map { days(from: $0, to: now) <= 7 } ?? true }

        func ask(_ name: String, _ item: FridgeItem, _ doubt: Doubt, grocery: GroceryItem?, need: Need?) {
            guard asked.insert(ObjectIdentifier(item)).inserted else { return }
            let dish = need?.dishes.first
            result.checks.append(Check(name: name, why: why(name, item, doubt, now: now),
                                       question: question(item, doubt, dish: dish, now: now),
                                       doubt: doubt, item: item, grocery: grocery, need: need))
        }

        for grocery in groceries where !grocery.isDone {
            let need = needs.first { Fridge.have(grocery.name, in: [$0.name]) }
            let day = need?.dishes.first?.day
            let found = matches(grocery.name, in: worth, now: now)
            guard !found.contains(where: { doubt($0, neededOn: day, now: now) == nil }),
                  let item = found.first, let reason = doubt(item, neededOn: day, now: now),
                  !isSettled(item, listed: grocery.createdAt, now: now) else { continue }
            ask(grocery.name, item, reason, grocery: grocery, need: need)
        }

        let listed = groceries.map(\.name)
        for need in needs where !Fridge.have(need.name, in: listed) {
            let day = need.dishes.first?.day
            let found = matches(need.name, in: worth, now: now)
            if let item = found.first(where: { doubt($0, neededOn: day, now: now) == nil }) {
                result.have.append(Have(need: need, item: item))
            } else if let item = found.first, let reason = doubt(item, neededOn: day, now: now) {
                if reason == .low, isSettled(item, listed: nil, now: now) {
                    result.have.append(Have(need: need, item: item))
                } else {
                    ask(need.name, item, reason, grocery: nil, need: need)
                }
            } else {
                result.missing.append(need)
            }
        }
        return result
    }

    private static func why(_ name: String, _ item: FridgeItem, _ doubt: Doubt, now: Date) -> String {
        var text = ""
        if Fridge.key(name) != Fridge.key(item.name) { text = "You have " + mid(item.name) + ". " }
        if item.checkedAt == nil, !item.quantity.isEmpty {
            text += "You bought " + item.quantity + " " + ago(item.addedAt, now: now)
        } else {
            text += seen(item, now: now)
        }
        if !item.note.isEmpty { text += ", " + mid(item.note) }
        text += "."
        switch doubt {
        case .low:
            if item.note.isEmpty { text += " Only some is left." }
        case .old:
            guard let useBy = item.useBy else { break }
            if days(from: useBy, to: now) <= 0 {
                text += " Use it by " + useBy.formatted(.dateTime.weekday(.wide)) + "."
            } else if let usual = Fridge.shelfLifeDays(name: item.name, place: item.place, isLeftover: false) {
                text += " It usually lasts \(usual) days."
            }
        case .forgotten: break
        }
        return text
    }

    private static func question(_ item: FridgeItem, _ doubt: Doubt, dish: OnePlan.Dish?, now: Date) -> String {
        switch doubt {
        case .low:
            guard let dish else { return "Still have enough?" }
            let today = days(from: now, to: dish.day) <= 0
            let day = today ? "today" : dish.day.formatted(.dateTime.weekday(.wide))
            return "Still have enough for " + day + "’s " + mid(dish.title) + "?"
        case .old:
            guard let useBy = item.useBy, days(from: useBy, to: now) <= 0, let dish else { return "Is it still good?" }
            return "Will it last until " + dish.day.formatted(.dateTime.weekday(.wide)) + "?"
        case .forgotten:
            return "Any left in the " + item.place.rawValue + "?"
        }
    }

    /// "Turkey chili and beef tacos": the planned dishes behind something on the list.
    static func reason(for name: String, in needs: [Need]) -> String? {
        let same = needs.filter { Fridge.key($0.name) == Fridge.key(name) }
        let found = same.isEmpty ? needs.filter { Fridge.have(name, in: [$0.name]) } : same
        var titles: [String] = []
        for dish in found.flatMap(\.dishes) where !titles.contains(dish.title) { titles.append(dish.title) }
        guard let first = titles.first else { return nil }
        let others = titles.dropFirst().map { mid($0) }
        if others.count > 2 { return list([first, others[0], "\(others.count - 1) more"]) }
        return list([first] + others)
    }

    /// The list by store section, in the order you walk the store.
    static func sections(_ groceries: [GroceryItem]) -> [(name: String, items: [GroceryItem])] {
        let names = GroceriesSection.sections
        return names.compactMap { name -> (name: String, items: [GroceryItem])? in
            let items = groceries.filter { $0.section == name || (name == "Other" && !names.contains($0.section)) }
            return items.isEmpty ? nil : (name: name, items: items)
        }
    }

    // MARK: Changes, each with its way back

    /// Yes, still have it: off the list, and the kitchen remembers that you looked.
    static func keep(_ check: Check, now: Date = .now, context: ModelContext) -> () -> Void {
        let item = check.item
        let checkedBefore = item.checkedAt, useByBefore = item.useBy
        item.checkedAt = now
        if check.doubt == .old { item.useBy = max(check.need?.dishes.first?.day ?? now, now) }
        let listed: [GroceryItem] = check.grocery.map { [$0] } ?? []
        let back = clear(listed, context: context)
        return {
            back()
            guard isAlive(item) else { return }
            item.checkedAt = checkedBefore
            item.useBy = useByBefore
        }
    }

    /// No: it stays on the list, or goes on it.
    static func buy(_ check: Check, context: ModelContext) -> () -> Void {
        let item = check.item
        let checkedBefore = item.checkedAt
        var added: [GroceryItem] = []
        if check.grocery == nil, let need = check.need { added = add([need], context: context) }
        // After adding, so the new line isn't asked about again.
        item.checkedAt = Date()
        return {
            for grocery in added where isAlive(grocery) { context.delete(grocery) }
            if isAlive(item) { item.checkedAt = checkedBefore }
        }
    }

    static func add(_ needs: [Need], context: ModelContext) -> [GroceryItem] {
        needs.map { need in
            let item = GroceryItem(name: need.name, quantity: need.quantity, section: need.section, trip: 1)
            context.insert(item)
            return item
        }
    }

    /// Takes things off the shopping list.
    static func clear(_ groceries: [GroceryItem], context: ModelContext) -> () -> Void {
        let copies = groceries.map { old -> GroceryItem in
            let twin = GroceryItem(name: old.name, quantity: old.quantity, section: old.section, trip: old.trip)
            twin.isDone = old.isDone
            twin.createdAt = old.createdAt
            return twin
        }
        for item in groceries { context.delete(item) }
        return { for twin in copies { context.insert(twin) } }
    }

    /// Takes things out of the kitchen.
    static func clear(_ items: [FridgeItem], context: ModelContext) -> () -> Void {
        let copies = items.map { $0.copy() }
        for item in items { context.delete(item) }
        return { for twin in copies { context.insert(twin) } }
    }

    /// Moves what you ticked off into the kitchen.
    static func putAway(_ groceries: [GroceryItem], stock: [FridgeItem], context: ModelContext) -> () -> Void {
        let bought = groceries.map {
            FridgeItem(name: $0.name, quantity: $0.quantity, place: FridgePlace.forSection($0.section))
        }
        let takeOut = bring(bought, stock: stock, context: context) { old in
            old.useBy == nil || Fridge.status(of: old) == .expired
        }
        let putBack = clear(groceries, context: context)
        return {
            takeOut()
            putBack()
        }
    }

    /// What you typed as at home: "eggs, 2 lb chicken, leftover chili".
    static func stocked(from text: String, now: Date = .now) -> [FridgeItem] {
        pieces(text).map { piece in
            let parsed = GroceryParser.parse(piece)
            let leftover = parsed.name.lowercased().hasPrefix("leftover ")
            let place: FridgePlace = leftover ? .fridge : FridgePlace.forSection(section(for: parsed.name))
            let item = FridgeItem(name: parsed.name, quantity: parsed.quantity, place: place, isLeftover: leftover, addedAt: now)
            item.checkedAt = now
            return item
        }
    }

    static func addToKitchen(_ items: [FridgeItem], stock: [FridgeItem], context: ModelContext) -> () -> Void {
        bring(items, stock: stock, context: context) { _ in true }
    }

    /// Whether cooking this recipe would use the item.
    static func uses(_ item: FridgeItem, in recipe: Recipe) -> Bool {
        recipe.ingredients.contains { line in
            let name = MealSwap.core(line)
            return !name.isEmpty && !isBasic(name) && Fridge.have(name, in: [item.name])
        }
    }

    /// Changes one kitchen item. The way back restores everything about it.
    static func change(_ item: FridgeItem, _ edit: (FridgeItem) -> Void) -> () -> Void {
        let before = item.copy()
        edit(item)
        return {
            guard isAlive(item) else { return }
            item.placeRaw = before.placeRaw
            item.useBy = before.useBy
            item.levelRaw = before.levelRaw
            item.checkedAt = before.checkedAt
            item.note = before.note
        }
    }

    /// Freezing (or thawing) starts a new date.
    static func move(_ item: FridgeItem, to place: FridgePlace) -> () -> Void {
        change(item) {
            $0.place = place
            $0.useBy = Fridge.defaultUseBy(name: $0.name, place: place, isLeftover: $0.isLeftover, from: Date())
        }
    }

    /// Two more days before it counts as past its date.
    static func extend(_ item: FridgeItem) -> () -> Void {
        change(item) {
            let cal = Calendar.current
            let from = max($0.useBy ?? Date(), cal.startOfDay(for: Date()))
            $0.useBy = cal.date(byAdding: .day, value: 2, to: from)
        }
    }

    /// Puts a kitchen item on the list too. Nil when it's there already.
    static func buyMore(_ item: FridgeItem, groceries: [GroceryItem], context: ModelContext) -> (() -> Void)? {
        let key = Fridge.key(item.name)
        guard !groceries.contains(where: { !$0.isDone && Fridge.key($0.name) == key }) else { return nil }
        let added = add([Need(name: item.name, quantity: "", section: section(for: item.name))], context: context)
        // You just looked at it, so there's no question about it before you shop.
        let putBack = change(item) { $0.checkedAt = Date() }
        return {
            for grocery in added where isAlive(grocery) { context.delete(grocery) }
            putBack()
        }
    }

    /// Adds items to the kitchen. Ones with the same name that `replacing` picks make room for them.
    private static func bring(_ items: [FridgeItem], stock: [FridgeItem], context: ModelContext,
                              replacing: (FridgeItem) -> Bool) -> () -> Void {
        let keys = Set(items.filter { !$0.isLeftover }.map { Fridge.key($0.name) })
        let old = stock.filter { !$0.isLeftover && keys.contains(Fridge.key($0.name)) && replacing($0) }
        let putBack = clear(old, context: context)
        for item in items { context.insert(item) }
        return {
            for item in items where isAlive(item) { context.delete(item) }
            putBack()
        }
    }

    /// "milk, 2 lb chicken" → two pieces.
    static func pieces(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
