import XCTest
@testable import Daily

final class OneFoodTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }

    private func item(_ id: String, _ kind: OneThing.Kind, _ start: Double, done: Bool = false) -> OneThing.Item {
        OneThing.Item(id: id, title: id.capitalized, start: at(start), end: at(start + 30), kind: kind,
                      symbol: "circle", done: done)
    }

    private func food(_ name: String, _ slot: MealSlot, _ minutes: Double, calories: Int? = nil, protein: Int? = nil) -> FoodEntry {
        FoodEntry(date: at(minutes), slot: slot, name: name, source: .cooked, calories: calories, protein: protein)
    }

    private func recipe(_ name: String, _ ingredients: String = "", slot: MealSlot = .dinner, protein: Int? = nil) -> Recipe {
        let r = Recipe(name: name, servings: 2, slot: slot, ingredients: ingredients)
        r.proteinPerServing = protein
        return r
    }

    // MARK: The next meal

    func testTheNextMealSkipsTheWorkoutButTheDotsDoNot() {
        let items = [item("breakfast", .meal, 0, done: true), item("gym", .workout, 200), item("dinner", .meal, 400)]
        XCTAssertEqual(OneFood.next(items, at: at(100))?.id, "dinner")
        XCTAssertEqual(OneFood.next(items, at: at(100), workouts: true)?.id, "gym")
    }

    func testAMealThatIsDueBeatsTheOneYouForgot() {
        let items = [item("breakfast", .meal, 0), item("lunch", .meal, 150), item("dinner", .meal, 600)]
        XCTAssertEqual(OneFood.next(items, at: at(100))?.id, "breakfast")
        // Lunch is due from 15 minutes before; breakfast would still ask until minute 180.
        XCTAssertEqual(OneFood.next(items, at: at(135))?.id, "lunch")
    }

    func testNothingLeadsOnceTheLastMealIsLongPast() {
        XCTAssertNil(OneFood.next([item("dinner", .meal, 0)], at: at(180)))
        XCTAssertNil(OneFood.next([item("dinner", .meal, 0, done: true)], at: at(10)))
    }

    // MARK: The day's meals

    private func meals(_ items: [OneThing.Item], _ entries: [FoodEntry]) -> [OneFood.Meal] {
        OneFood.meals(items: items, entries: entries, planned: { $0 != .lunch },
                      nutrition: { _ in (protein: 40, calories: 600) })
    }

    func testWhatYouLoggedStandsInForThePlan() {
        let list = meals([item("breakfast", .meal, 0, done: true), item("dinner", .meal, 600)],
                         [food("Toast", .breakfast, 20, calories: 300, protein: 9)])
        XCTAssertEqual(list.map(\.title), ["Toast", "Dinner"])
        XCTAssertEqual(list[0].start, at(0), "It sits at breakfast's own time")
        XCTAssertEqual(list[0].protein, 9)
        XCTAssertEqual(list[1].protein, 40)
        XCTAssertEqual(OneFood.line(for: list[0]), "Breakfast, 9 g protein, 300 cal")
    }

    func testASnackOutsideThePlanAndASecondLunchGetTheirOwnLines() {
        let list = meals([item("lunch", .meal, 200, done: true), item("gym", .workout, 300)],
                         [food("Soup", .lunch, 205), food("Sandwich", .lunch, 230), food("Apple", .snack, 100)])
        XCTAssertEqual(list.map(\.title), ["Apple", "Soup", "Sandwich"])
        XCTAssertEqual(list.map(\.id), ["snack", "lunch", "lunch-1"])
        XCTAssertTrue(list.allSatisfy(\.done))
    }

    func testCheckedOffWithoutLoggingClaimsNoNumbers() {
        let list = meals([item("dinner", .meal, 0, done: true)], [])
        XCTAssertNil(list[0].protein)
        XCTAssertEqual(OneFood.line(for: list[0]), "Dinner, nothing logged")
    }

    func testAMealWithNothingPlannedSaysSo() {
        let list = meals([item("lunch", .meal, 200)], [])
        XCTAssertFalse(list[0].planned)
        XCTAssertEqual(OneFood.line(for: list[0]), OneFood.time(at(200)) + ", nothing planned yet")
    }

    func testBeforeAndAfterTraining() {
        XCTAssertEqual(OneFood.when(.snack, start: at(60), workout: "Chest", at: at(0)), "Snack, after chest")
        XCTAssertEqual(OneFood.when(.lunch, start: at(0), workout: "Chest", at: at(60)), "Lunch, before chest")
        XCTAssertEqual(OneFood.when(.dinner, start: at(0), workout: nil, at: nil), "Dinner at " + OneFood.time(at(0)))
    }

    // MARK: Protein bar

    func testTheBarHasAPiecePerMealAndTheRestStaysOpen() {
        let bar = OneFood.segments(eaten: [30, 0, 40], planned: [20], goal: 100)
        XCTAssertEqual(bar.map(\.part), [.eaten, .eaten, .planned, .open])
        XCTAssertEqual(bar.map(\.share), [0.3, 0.4, 0.2, 0.1])
    }

    func testTheBarIsFullPastTheGoal() {
        let bar = OneFood.segments(eaten: [100], planned: [100], goal: 140)
        XCTAssertEqual(bar.map(\.share), [0.5, 0.5])
        XCTAssertEqual(OneFood.segments(eaten: [], planned: [], goal: 0), [OneFood.Segment(id: 0, share: 1, part: .open)])
    }

    func testDaySum() {
        XCTAssertEqual(OneFood.daySum(protein: 120, calories: 0), "120 g of protein.")
        XCTAssertEqual(OneFood.daySum(protein: 20, calories: 500), "20 g of protein and 500 calories.")
        XCTAssertEqual(OneFood.daySum(protein: 0, calories: 0), "Nothing more to eat today.")
    }

    // MARK: Recipes

    func testWhatYouCanMakeNowComesFirst() {
        let curry = recipe("Curry", "1 lb chicken thighs\n1 can coconut milk")
        let eggs = recipe("Eggs on toast", "2 eggs\n2 slices bread", slot: .breakfast)
        let plain = recipe("Family stew")
        let stock = [FridgeItem(name: "Eggs", addedAt: base), FridgeItem(name: "Bread", place: .pantry, addedAt: base)]
        let picks = OneFood.picks([plain, curry, eggs], stock: stock, now: base)
        XCTAssertEqual(picks.map(\.recipe.name), ["Eggs on toast", "Curry", "Family stew"])
        XCTAssertEqual(picks.map(\.haveAll), [true, false, false])
    }

    func testLeftoversAreNotIngredients() {
        let bowl = recipe("Chicken bowl", "1 lb chicken")
        let stock = [FridgeItem(name: "Leftover chicken curry", isLeftover: true, addedAt: base)]
        XCTAssertEqual(OneFood.picks([bowl], stock: stock, now: base).map(\.haveAll), [false])
    }

    func testChipsOnlyShowWhatTheyWouldFind() {
        let curry = recipe("Curry", protein: 42)
        let toast = recipe("Toast", slot: .breakfast, protein: 9)
        let one = OneFood.picks([toast], stock: [], now: base)
        XCTAssertEqual(OneFood.filters(for: one), [.canMake])
        let two = OneFood.picks([toast, curry], stock: [], now: base)
        XCTAssertEqual(OneFood.filters(for: two), [.canMake, .highProtein, .slot(.breakfast), .slot(.dinner)])
        curry.feelingRaw = RestaurantFeeling.loved.rawValue
        XCTAssertEqual(OneFood.search("", filter: .best, in: two).map(\.recipe.name), ["Curry"])
        XCTAssertEqual(OneFood.search("toa", filter: nil, in: two).map(\.recipe.name), ["Toast"])
    }

    func testTheSentenceUnderARecipe() {
        let r = recipe("Salmon", protein: 46)
        r.caloriesPerServing = 690
        XCTAssertEqual(OneFood.about(r), "Makes 2 servings. 46 g protein and 690 cal each.")
        r.note = "Reheats well"
        r.servings = 12
        r.yieldUnit = "nuggets"
        r.unitsPerMeal = 6
        r.proteinPerServing = 5
        r.caloriesPerServing = 50
        XCTAssertEqual(OneFood.about(r), "Makes 12 nuggets. 30 g protein and 300 cal a meal. Reheats well.")
    }

    // MARK: Steps

    func testAStepSplitsAtItsFirstShortSentence() {
        XCTAssertEqual(OneFood.step("Sear the salmon. Skin side down, don’t move it."),
                       OneFood.Step(title: "Sear the salmon", detail: "Skin side down, don’t move it."))
        XCTAssertEqual(OneFood.step("Rice: rinse it, then cook it"),
                       OneFood.Step(title: "Rice", detail: "Rinse it, then cook it"))
        XCTAssertEqual(OneFood.step("Bake for 20 minutes."), OneFood.Step(title: "Bake for 20 minutes", detail: ""))
    }

    func testStepsLoseTheirOwnNumbersAndKeepShortForms() {
        XCTAssertEqual(OneFood.step("3. Chop the onion").title, "Chop the onion")
        XCTAssertEqual(OneFood.step("Step 2: Chop the onion").title, "Chop the onion")
        XCTAssertEqual(OneFood.step("Add 2 tbsp. oil and stir"), OneFood.Step(title: "Add 2 tbsp. oil and stir", detail: ""))
    }

    func testIngredientsAStepNames() {
        let list = ["2 salmon fillets", "1 cup rice", "salt and pepper"]
        XCTAssertEqual(OneFood.mentioned(in: "Sear the salmon and flip it", ingredients: list), ["2 salmon fillets"])
        XCTAssertEqual(OneFood.mentioned(in: "Let it rest", ingredients: list), [])
        XCTAssertEqual(OneFood.mentioned(in: "Boil the egg", ingredients: ["1 tbsp olive oil", "2 eggs"]), ["2 eggs"])
    }

    func testClock() {
        XCTAssertEqual(OneFood.clock(300), "5:00")
        XCTAssertEqual(OneFood.clock(65), "1:05")
        XCTAssertEqual(OneFood.clock(3900), "1:05:00")
        XCTAssertEqual(OneFood.clock(-3), "0:00")
    }

    // MARK: Logging

    func testWhatYouHaveALot() {
        func ago(_ days: Double) -> Double { -days * 24 * 60 }
        let history: [FoodEntry] = [
            food("Tacos", .dinner, ago(1), calories: 610, protein: 38), food("tacos ", .dinner, ago(9), calories: 500),
            food("Yogurt bowl", .breakfast, ago(2)), food("Yogurt bowl", .breakfast, ago(3), calories: 410, protein: 28),
            food("Yogurt bowl", .breakfast, ago(4), calories: 100),
            food("Pizza", .dinner, ago(5)),
            food("Ramen", .dinner, ago(61)), food("Ramen", .dinner, ago(62))
        ]
        let list = OneFood.usuals(history, now: base)
        XCTAssertEqual(list.map(\.name), ["Yogurt bowl", "Tacos"], "Once isn’t a lot, and two months back doesn’t count")
        XCTAssertEqual(list.map(\.count), [3, 2])
        XCTAssertEqual(list[0].calories, 410, "The last one had no numbers, so the one before it counts")
        XCTAssertEqual(list[1].protein, 38)
    }

    func testTypedNamesMatchRecipesThenHistory() {
        let curry = recipe("Chicken curry", protein: 42)
        let history = [food("Toast", .breakfast, -100, calories: 300)]
        XCTAssertEqual(OneFood.match(" chicken Curry", recipes: [curry], food: history)?.protein, 42)
        XCTAssertEqual(OneFood.match("toast", recipes: [curry], food: history)?.calories, 300)
        XCTAssertNil(OneFood.match("toast with jam", recipes: [curry], food: history))
        XCTAssertNil(OneFood.match("  ", recipes: [curry], food: history))
    }

    // MARK: Adding a recipe

    func testPastedLinksAndText() {
        let link = OneFood.pasted(" https://www.tiktok.com/@cook/video/1 ")
        XCTAssertEqual(link.link, "https://www.tiktok.com/@cook/video/1")
        XCTAssertEqual(link.text, "")
        let words = OneFood.pasted("Chili\n1 lb turkey\n1 can beans")
        XCTAssertEqual(words.link, "")
        XCTAssertEqual(words.text, "Chili\n1 lb turkey\n1 can beans")
        let both = OneFood.pasted("Best chili ever, 1 lb turkey and beans\nhttps://example.com/chili")
        XCTAssertEqual(both.link, "https://example.com/chili")
        XCTAssertEqual(both.text, "Best chili ever, 1 lb turkey and beans")
    }

    func testMealsThatAreNotRecipesYet() {
        let history = [food("Ramen", .dinner, -300), food("ramen", .dinner, -200), food("Leftover Curry", .lunch, -100)]
        let list = OneFood.withoutRecipe(history, recipes: [recipe("Curry")])
        XCTAssertEqual(list.map(\.name), ["ramen"])
        let made = OneFood.recipe(from: food("Ramen", .lunch, 0, calories: 700, protein: 30))
        XCTAssertEqual(made.servings, 1)
        XCTAssertEqual(made.slot, .lunch)
        XCTAssertEqual(made.caloriesPerServing, 700)
    }

    // MARK: Eating out

    /// Monday Oct 5, 2026 is `day(0)`; now is Thursday the 22nd.
    func testWhenYouWereLastThere() {
        let now = day(17, hour: 12)
        func line(_ visits: [Date], want: Bool = false) -> String { OneFood.visitLine(visits, wantToTry: want, now: now) }
        XCTAssertEqual(line([], want: true), "You wanted to try it")
        XCTAssertEqual(line([]), "Not logged yet")
        XCTAssertEqual(line([day(1), day(17)]), "Twice this month")
        XCTAssertEqual(line([day(0), day(1), day(2)]), "3 times this month")
        XCTAssertEqual(line([day(17, hour: 8)]), "Today")
        XCTAssertEqual(line([day(16, hour: 20)]), "Yesterday")
        XCTAssertEqual(line([day(11)]), "Last " + day(11).formatted(.dateTime.weekday(.wide)))
        XCTAssertEqual(line([day(2)]), "This month")
        XCTAssertEqual(line([day(-40)]), "In " + day(-40).formatted(.dateTime.month(.wide)))
        XCTAssertEqual(line([day(-400)]), "In " + day(-400).formatted(.dateTime.month(.wide).year()))
    }

    func testPlacesStartWithWhereYouWereLast() {
        let thai = Restaurant(name: "Corner Thai"), tacos = Restaurant(name: "Rosa’s Tacos")
        let noodles = Restaurant(name: "Noodle House", wantToTry: true), bowl = Restaurant(name: "Green Bowl")
        let visits = [thai.id: [at(-900)], tacos.id: [at(-2000), at(-10)]]
        XCTAssertEqual(OneFood.places([bowl, noodles, thai, tacos], visits: visits).map(\.name),
                       ["Rosa’s Tacos", "Corner Thai", "Noodle House", "Green Bowl"])
    }
}
