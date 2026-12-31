import XCTest
import SwiftData
@testable import Daily

final class OneKitchenTests: XCTestCase {
    private let cal = Calendar.current

    /// Noon on Sunday, January 17, 2027. The week planned here starts the day after.
    private var now: Date { cal.date(from: DateComponents(year: 2027, month: 1, day: 17, hour: 12)) ?? .distantPast }

    /// Midnight, `days` from that Sunday: 1 is Monday the 18th.
    private func day(_ days: Int) -> Date {
        cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: now)) ?? now
    }

    private func item(_ name: String, bought: Int = -1, useBy: Int? = nil, level: FridgeLevel = .plenty,
                      place: FridgePlace = .fridge, leftover: Bool = false) -> FridgeItem {
        let item = FridgeItem(name: name, place: place, isLeftover: leftover, addedAt: day(bought))
        item.useBy = useBy.map { day($0) }
        item.level = level
        return item
    }

    private func dinner(_ title: String, _ days: Int) -> OnePlan.Dish {
        OnePlan.Dish(day: day(days), slot: .dinner, title: title)
    }

    private func need(_ name: String, for dish: OnePlan.Dish) -> PantryMatch.Need {
        PantryMatch.Need(name: name, quantity: "", section: "Pantry", dishes: [dish])
    }

    // MARK: Words

    func testStateSaysWhatsAtHome() {
        let stock = [item("Spinach", useBy: 2), item("Rice", place: .pantry), item("Chicken thighs", useBy: 5, level: .some)]
        let list = [GroceryItem(name: "Limes", section: "Produce", trip: 1)]
        func state(_ line: String) -> PantryMatch.State {
            PantryMatch.state(of: line, stock: stock, groceries: list, now: now)
        }
        XCTAssertEqual(state("1 bag spinach"), .have("Use it soon"))
        XCTAssertEqual(state("2 cups rice"), .have("Plenty at home"))
        XCTAssertEqual(state("1 lb chicken thighs, trimmed"), .have("Some at home"))
        XCTAssertEqual(state("3 limes"), .onList)
        XCTAssertEqual(state("1 can black beans"), .missing)
        XCTAssertEqual(state("1 tbsp olive oil"), .have("You likely have it"))
    }

    func testFreshFoodSaysWhenYouBoughtIt() {
        let eggs = item("Eggs", bought: -1, useBy: 20)
        XCTAssertEqual(PantryMatch.words(for: eggs, now: now), "Bought yesterday")
        eggs.checkedAt = now
        XCTAssertEqual(PantryMatch.words(for: eggs, now: now), "Plenty at home")
    }

    func testExpiredFoodAndLeftoversDontCount() {
        let stock = [item("Spinach", useBy: -1), item("Leftover chicken curry", useBy: 3, leftover: true)]
        XCTAssertEqual(PantryMatch.state(of: "1 bag spinach", stock: stock, groceries: [], now: now), .missing)
        XCTAssertEqual(PantryMatch.state(of: "1 lb chicken", stock: stock, groceries: [], now: now), .missing)
    }

    func testDetailReadsAsOneLine() {
        XCTAssertEqual(PantryMatch.detail(item("Spinach", bought: -8, useBy: 2), now: now), "Bought 8 days ago, use it soon")
        XCTAssertEqual(PantryMatch.detail(item("Ground turkey", bought: 0, useBy: 1), now: now), "Bought today, use it by tomorrow")
        let curry = item("Leftover curry", bought: -1, useBy: 3, leftover: true)
        curry.quantity = "2 servings"
        XCTAssertEqual(PantryMatch.detail(curry, now: now), "Cooked yesterday, 2 servings")
    }

    func testAgo() {
        XCTAssertEqual(PantryMatch.ago(day(-13), now: now), "13 days ago")
        XCTAssertEqual(PantryMatch.ago(day(-22), now: now), "3 weeks ago")
        XCTAssertEqual(PantryMatch.ago(day(-3), now: now), day(-3).formatted(.dateTime.weekday(.wide)))
        // 70 days back is November 8, 2026: another year.
        XCTAssertTrue(PantryMatch.ago(day(-70), now: now).hasSuffix("2026"))
    }

    func testNamesInsideASentence() {
        XCTAssertEqual(PantryMatch.mid("Turkey chili"), "turkey chili")
        XCTAssertEqual(PantryMatch.mid("BBQ ribs"), "BBQ ribs")
        XCTAssertEqual(PantryMatch.list(["Mon", "Wed", "Fri"]), "Mon, Wed and Fri")
        XCTAssertEqual(PantryMatch.list(["Mon"]), "Mon")
        XCTAssertEqual(PantryMatch.list([]), "")
    }

    // MARK: Amounts

    func testAmountsAddUp() {
        XCTAssertEqual(PantryMatch.total(["1 lb", "2 lb"]), "3 lb")
        XCTAssertEqual(PantryMatch.total(["1 1/2 cups", "1 cup"]), "2.5 cups")
        XCTAssertEqual(PantryMatch.total(["1 can", "1 can"]), "2 cans")
        XCTAssertEqual(PantryMatch.total(["1 can", "2 cups"]), "1 can + 2 cups")
        XCTAssertEqual(PantryMatch.total(["2", "", "1"]), "3")
        XCTAssertEqual(PantryMatch.total(["1/2 cup"]), "1/2 cup")
        XCTAssertEqual(PantryMatch.total([]), "")
    }

    func testEntrySplitsAmountAndName() {
        let rice = PantryMatch.entry("1 1/2 cups rice, rinsed")
        XCTAssertEqual(rice.name, "Rice")
        XCTAssertEqual(rice.quantity, "1 1/2 cups")
        let limes = PantryMatch.entry("limes")
        XCTAssertEqual(limes.name, "Limes")
        XCTAssertEqual(limes.quantity, "")
    }

    func testRiceIsNotFrozen() {
        XCTAssertEqual(PantryMatch.section(for: "Rice"), "Pantry")
        XCTAssertEqual(PantryMatch.section(for: "Frozen peas"), "Frozen")
        XCTAssertEqual(PantryMatch.section(for: "Limes"), "Produce")
    }

    func testNeedsMergeDishesAndSkipBasics() {
        let chili = dinner("Turkey chili", 1), tacos = dinner("Tacos", 3)
        let needs = PantryMatch.needs(of: [(lines: ["1 lb ground turkey", "1 onion", "salt"], dishes: [chili]),
                                           (lines: ["2 onions", "3 limes"], dishes: [tacos])])
        XCTAssertEqual(needs.map(\.name), ["Ground turkey", "Onion", "Limes"])
        XCTAssertEqual(needs[1].quantity, "3")
        XCTAssertEqual(needs[1].dishes, [chili, tacos])
        XCTAssertEqual(PantryMatch.reason(for: "Onions", in: needs), "Turkey chili and tacos")
        XCTAssertNil(PantryMatch.reason(for: "Milk", in: needs))
    }

    // MARK: Before you shop

    func testShopSortsWhatYouNeed() {
        let bowls = dinner("Chicken bowls", 2)
        let stock = [item("Rice", place: .pantry), item("Chicken thighs", bought: -9, useBy: 5, level: .some)]
        let needs = [need("Rice", for: bowls), need("Chicken thighs", for: bowls), need("Broccoli", for: bowls)]
        let shop = PantryMatch.shop(needs: needs, groceries: [], stock: stock, now: now)
        XCTAssertEqual(shop.have.map { $0.need.name }, ["Rice"])
        XCTAssertEqual(shop.missing.map(\.name), ["Broccoli"])
        XCTAssertEqual(shop.checks.map(\.name), ["Chicken thighs"])
        let weekday = day(2).formatted(.dateTime.weekday(.wide))
        XCTAssertEqual(shop.checks.first?.question, "Still have enough for " + weekday + "’s chicken bowls?")
        XCTAssertEqual(shop.checks.first?.why, "Bought 9 days ago. Only some is left.")
    }

    func testChecksAreOnlyAboutTheListAndTheDishes() {
        let stock = [item("Spinach", bought: -8, useBy: -3), item("Milk", useBy: 6)]
        XCTAssertTrue(PantryMatch.shop(needs: [], groceries: [], stock: stock, now: now).checks.isEmpty)
        let list = [GroceryItem(name: "Spinach", section: "Produce", trip: 1), GroceryItem(name: "Milk", section: "Dairy", trip: 1)]
        let checks = PantryMatch.shop(needs: [], groceries: list, stock: stock, now: now).checks
        XCTAssertEqual(checks.map(\.name), ["Spinach"])
        XCTAssertEqual(checks.first?.question, "Is it still good?")
        XCTAssertEqual(checks.first?.why, "Bought 8 days ago. It usually lasts 5 days.")
        list[0].isDone = true
        XCTAssertTrue(PantryMatch.shop(needs: [], groceries: list, stock: stock, now: now).checks.isEmpty)
    }

    func testAnAnswerIsntAskedForAgain() {
        let chicken = item("Chicken thighs", bought: -9, useBy: 5, level: .some)
        let needs = [need("Chicken thighs", for: dinner("Bowls", 2))]
        chicken.checkedAt = now
        let shop = PantryMatch.shop(needs: needs, groceries: [], stock: [chicken], now: now)
        XCTAssertTrue(shop.checks.isEmpty)
        XCTAssertEqual(shop.have.count, 1)
    }

    func testWhatMakesTheKitchenUnsure() {
        XCTAssertNil(PantryMatch.doubt(item("Milk", useBy: 3), neededOn: day(3), now: now))
        XCTAssertEqual(PantryMatch.doubt(item("Milk", useBy: 2), neededOn: day(3), now: now), .old)
        XCTAssertEqual(PantryMatch.doubt(item("Milk", useBy: 4, level: .some), neededOn: nil, now: now), .low)
        XCTAssertEqual(PantryMatch.doubt(item("Taco shells", bought: -30, place: .pantry), neededOn: nil, now: now), .forgotten)
        XCTAssertNil(PantryMatch.doubt(item("Taco shells", bought: -29, place: .pantry), neededOn: nil, now: now))
        // More than a week past its date: just buy it.
        let old = item("Spinach", bought: -20, useBy: -8)
        let shop = PantryMatch.shop(needs: [need("Spinach", for: dinner("Bowls", 1))], groceries: [], stock: [old], now: now)
        XCTAssertEqual(shop.missing.count, 1)
        XCTAssertTrue(shop.checks.isEmpty)
    }

    func testTypedKitchenItems() {
        let items = PantryMatch.stocked(from: "eggs, 2 lb chicken thighs,, rice\nleftover chili", now: now)
        XCTAssertEqual(items.map(\.name), ["Eggs", "Chicken thighs", "Rice", "Leftover chili"])
        XCTAssertEqual(items.map(\.place), [.fridge, .fridge, .pantry, .fridge])
        XCTAssertEqual(items[1].quantity, "2 lb")
        XCTAssertTrue(items[3].isLeftover)
        XCTAssertEqual(PantryMatch.seen(items[0], now: now), "Checked today")
    }

    // MARK: Filling dinners

    private func empty(_ days: Int, trains: Bool = false) -> OnePlan.EmptyDinner {
        OnePlan.EmptyDinner(day: day(days), trains: trains)
    }

    func testFillGivesWorkoutDaysTheMostProtein() {
        let recipes = [
            OnePlan.Candidate(title: "Chili", protein: 40, missing: 3),
            OnePlan.Candidate(title: "Pasta", protein: 25, missing: 0),
            OnePlan.Candidate(title: "Salmon", protein: 50, missing: 5),
            OnePlan.Candidate(title: "Tacos", protein: 30, missing: 1)
        ]
        let picks = OnePlan.fill([empty(3, trains: true), empty(1), empty(2)], from: recipes, taken: [])
        XCTAssertEqual(picks.map(\.day), [day(1), day(2), day(3)])
        XCTAssertEqual(picks.map(\.title), ["Pasta", "Tacos", "Salmon"])
    }

    func testFillUsesFoodThatGoesOffFirst() {
        let recipes = [
            OnePlan.Candidate(title: "Pasta", missing: 0),
            OnePlan.Candidate(title: "Spinach pie", missing: 2, saves: "Spinach", useBy: day(2)),
            OnePlan.Candidate(title: "Spinach soup", missing: 4, saves: "Spinach", useBy: day(2))
        ]
        // The pie saves the spinach, so the soup has nothing left to save.
        XCTAssertEqual(OnePlan.fill([empty(1), empty(2)], from: recipes, taken: []).map(\.title), ["Spinach pie", "Pasta"])
        // By Wednesday it's too late for the spinach.
        XCTAssertEqual(OnePlan.fill([empty(3)], from: recipes, taken: []).map(\.title), ["Pasta"])
    }

    func testFillRepeatsOnlyWhenItRunsOut() {
        let recipes = [OnePlan.Candidate(title: "Chili"), OnePlan.Candidate(title: "Pasta"), OnePlan.Candidate(title: "Tacos")]
        XCTAssertEqual(OnePlan.fill([empty(1), empty(2)], from: recipes, taken: ["Chili"]).map(\.title), ["Pasta", "Tacos"])
        XCTAssertEqual(OnePlan.fill([empty(1), empty(2), empty(3)], from: recipes, taken: ["Chili"]).map(\.title),
                       ["Pasta", "Tacos", "Chili"])
        XCTAssertTrue(OnePlan.fill([empty(1)], from: [], taken: []).isEmpty)
    }

    func testCandidatesLeaveOutWhatYouDidntLike() {
        let chili = Recipe(name: "Chili", servings: 4, slot: .dinner, ingredients: "1 lb ground turkey\n1 bag spinach\nsalt")
        chili.proteinPerServing = 35
        let stew = Recipe(name: "Stew", servings: 4, slot: .dinner)
        stew.feelingRaw = "disliked"
        let bowl = Recipe(name: "Bowl", servings: 2, slot: .lunch)
        let stock = [item("Spinach", useBy: 2)]
        let one = OnePlan.candidates(from: [chili, stew, bowl], stock: stock, through: day(7), count: 1, now: now)
        XCTAssertEqual(one, [OnePlan.Candidate(title: "Chili", protein: 35, missing: 1, saves: "Spinach", useBy: day(2))])
        let two = OnePlan.candidates(from: [chili, stew, bowl], stock: stock, through: day(7), count: 2, now: now)
        XCTAssertEqual(two.map(\.title), ["Chili", "Bowl"])
    }

    func testReasonUnderADinner() {
        XCTAssertEqual(OnePlan.reason(protein: 48, workout: "Chest", saves: nil), "48 g of protein after chest")
        XCTAssertEqual(OnePlan.reason(protein: 48, workout: nil, saves: "Spinach"), "Uses up the spinach")
        XCTAssertNil(OnePlan.reason(protein: nil, workout: "Chest", saves: nil))
    }

    // MARK: Prep

    func testCooksCountRealServings() {
        let chili = Recipe(name: "Chili", servings: 2, slot: .dinner, ingredients: "1 lb ground turkey")
        let dishes = [dinner("Chili", 1), dinner("Chili", 3), dinner("Chili", 4), dinner("Something else", 2)]
        let cooks = OnePlan.cooks(for: dishes, recipes: [chili])
        XCTAssertEqual(cooks.count, 1)
        XCTAssertEqual(cooks[0].batches, 2)
        XCTAssertEqual(cooks[0].meals, 4)
        // Two batches need twice as much.
        XCTAssertEqual(OnePlan.needs(for: dishes, recipes: [chili]).map(\.quantity), ["2 lb"])
        XCTAssertEqual(OnePlan.cover(cooks), "1 dish covers 3 dinners.")
    }

    func testPrepLeavesTheEndOfTheWeekForLater() {
        let recipes = [Recipe(name: "Chili", servings: 4, slot: .dinner), Recipe(name: "Salmon", servings: 1, slot: .dinner)]
        // Cooked on Sunday, food keeps until Thursday the 21st.
        let cooks = OnePlan.cooks(for: [dinner("Chili", 4), dinner("Salmon", 5)], recipes: recipes)
        let prep = OnePlan.prep(cooks, monday: day(1), now: now)
        XCTAssertEqual(prep.day, day(0))
        XCTAssertEqual(prep.ahead.map(\.title), ["Chili"])
        XCTAssertEqual(prep.later.map(\.title), ["Salmon"])
        // Once that Sunday is over there's no prep day to name.
        let late = OnePlan.prep(cooks, monday: day(1), now: day(1))
        XCTAssertNil(late.day)
        XCTAssertEqual(late.ahead.count, 2)
    }

    func testCoverNamesEveryMeal() {
        let lunch = OnePlan.Dish(day: day(2), slot: .lunch, title: "Chili")
        let cooks = [OnePlan.Cook(title: "Chili", dishes: [dinner("Chili", 1), lunch], makes: 4, lines: []),
                     OnePlan.Cook(title: "Tacos", dishes: [dinner("Tacos", 3)], makes: 2, lines: [])]
        XCTAssertEqual(OnePlan.cover(cooks), "2 dishes cover 2 dinners and 1 lunch.")
        let monday = day(1).formatted(.dateTime.weekday(.abbreviated))
        let tuesday = day(2).formatted(.dateTime.weekday(.abbreviated))
        XCTAssertEqual(OnePlan.when(cooks[0].dishes), monday + " dinner and " + tuesday + " lunch")
        XCTAssertEqual(OnePlan.when(cooks[1].dishes), day(3).formatted(.dateTime.weekday(.abbreviated)))
    }
}

/// Changes that touch the database, each with its way back.
@MainActor
final class OneKitchenUndoTests: XCTestCase {
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: FridgeItem.self, GroceryItem.self, Recipe.self, MealPlan.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func kitchen(_ context: ModelContext) throws -> [FridgeItem] {
        try context.fetch(FetchDescriptor<FridgeItem>(sortBy: [SortDescriptor(\.name)]))
    }

    private func list(_ context: ModelContext) throws -> [GroceryItem] {
        try context.fetch(FetchDescriptor<GroceryItem>(sortBy: [SortDescriptor(\.name)]))
    }

    func testCookingTakesIngredientsDownAStep() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let recipe = Recipe(name: "Turkey chili", servings: 4, slot: .dinner, ingredients: "1 lb ground turkey\n1 onion\n1 tbsp olive oil")
        let turkey = FridgeItem(name: "Ground turkey")
        let onion = FridgeItem(name: "Onions")
        onion.level = .some
        let oil = FridgeItem(name: "Olive oil", place: .pantry)
        let leftover = FridgeItem(name: "Leftover ground turkey", isLeftover: true)
        let stock = [turkey, onion, oil, leftover]
        context.insert(recipe)
        for item in stock { context.insert(item) }

        let undo = PantryMatch.cooked(recipe, stock: stock, context: context)
        XCTAssertEqual(stock.map(\.level), [.some, .some, .plenty, .plenty])
        XCTAssertEqual(turkey.note, "some used in turkey chili")
        undo()
        XCTAssertEqual(stock.map(\.level), [.plenty, .some, .plenty, .plenty])
        XCTAssertEqual(turkey.note, "")
    }

    func testAddMissingSkipsHomeAndList() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let recipe = Recipe(name: "Bowls", servings: 4, slot: .dinner, ingredients: "2 cups rice\n3 limes\n1 head broccoli\nsalt")
        let rice = FridgeItem(name: "Rice", place: .pantry)
        let limes = GroceryItem(name: "Limes", section: "Produce", trip: 1)
        context.insert(recipe)
        context.insert(rice)
        context.insert(limes)
        XCTAssertEqual(PantryMatch.addMissing(recipe, stock: [rice], groceries: [limes], context: context), 1)
        let items = try list(context)
        XCTAssertEqual(items.map(\.name), ["Broccoli", "Limes"])
        XCTAssertEqual(items.first?.quantity, "1 head")
        XCTAssertEqual(items.first?.section, "Produce")
    }

    func testClearingTheKitchenComesBackTheSame() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let rice = FridgeItem(name: "Rice", quantity: "2 bags", place: .pantry)
        rice.level = .some
        context.insert(rice)
        context.insert(FridgeItem(name: "Spinach"))
        try context.save()

        let undo = PantryMatch.clear(try kitchen(context), context: context)
        try context.save()
        XCTAssertTrue(try kitchen(context).isEmpty)
        undo()
        let back = try kitchen(context)
        XCTAssertEqual(back.map(\.name), ["Rice", "Spinach"])
        XCTAssertEqual(back.first?.quantity, "2 bags")
        XCTAssertEqual(back.first?.level, FridgeLevel.some)
        XCTAssertNil(back.first?.useBy)
    }

    func testPutAwayRefreshesThePantryAndUndoes() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let rice = FridgeItem(name: "Rice", place: .pantry)
        rice.level = .some
        context.insert(rice)
        let bought = GroceryItem(name: "Rice", quantity: "1 bag", section: "Pantry", trip: 1)
        bought.isDone = true
        context.insert(bought)
        try context.save()

        let undo = PantryMatch.putAway([bought], stock: [rice], context: context)
        try context.save()
        XCTAssertEqual(try kitchen(context).map(\.level), [.plenty])
        XCTAssertEqual(try kitchen(context).first?.quantity, "1 bag")
        XCTAssertTrue(try list(context).isEmpty)
        undo()
        try context.save()
        XCTAssertEqual(try kitchen(context).map(\.level), [.some])
        XCTAssertEqual(try list(context).map(\.isDone), [true])
    }

    func testAnsweringACheck() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let chicken = FridgeItem(name: "Chicken thighs", useBy: Date().addingTimeInterval(9 * 86400))
        chicken.level = .some
        let listed = GroceryItem(name: "Chicken thighs", section: "Protein", trip: 1)
        context.insert(chicken)
        context.insert(listed)
        try context.save()

        let first = PantryMatch.shop(needs: [], groceries: [listed], stock: [chicken]).checks
        XCTAssertEqual(first.count, 1)
        guard let check = first.first else { return }
        let undoYes = PantryMatch.keep(check, context: context)
        try context.save()
        XCTAssertTrue(try list(context).isEmpty)
        undoYes()
        try context.save()
        XCTAssertNil(chicken.checkedAt)

        let again = PantryMatch.shop(needs: [], groceries: try list(context), stock: [chicken]).checks
        guard let second = again.first else { return XCTFail("Expected the question back") }
        _ = PantryMatch.buy(second, context: context)
        XCTAssertEqual(try list(context).count, 1)
        XCTAssertTrue(PantryMatch.shop(needs: [], groceries: try list(context), stock: [chicken]).checks.isEmpty)
    }

    func testSettingAndClearingADinner() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let undo = OnePlan.setDinner("Tacos", on: Date(), plans: [], context: context)
        let plans = try context.fetch(FetchDescriptor<MealPlan>())
        XCTAssertEqual(plans.map(\.title), ["Tacos"])
        let undoClear = OnePlan.setDinner(nil, on: Date(), plans: plans, context: context)
        try context.save()
        XCTAssertTrue(try context.fetch(FetchDescriptor<MealPlan>()).isEmpty)
        undoClear()
        XCTAssertEqual(try context.fetch(FetchDescriptor<MealPlan>()).map(\.title), ["Tacos"])
        // The first plan is gone, so its Undo leaves the new one alone.
        undo()
        XCTAssertEqual(try context.fetch(FetchDescriptor<MealPlan>()).count, 1)
    }

    func testOldBackupsStillReadTheKitchen() throws {
        let json = #"{"name":"Rice","quantity":"","place":"pantry","addedAt":0,"isLeftover":false,"note":""}"#
        let old = try JSONDecoder().decode(Backup.KitchenDTO.self, from: Data(json.utf8))
        XCTAssertNil(old.level)
        XCTAssertNil(old.checkedAt)
    }
}
