import XCTest

/// The clips, one test each. `video/film.py` runs them and records the Simulator; `video/README.md` has the
/// clip list. Run on their own they are skipped.
final class FilmTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var isPro: Bool { ProcessInfo.processInfo.environment["DAILY_DEMO_AI"] == "1" }

    /// Allows notifications once, off camera, so the rest and cooking timers never bring up the alert.
    @MainActor
    func test00Permissions() throws {
        let stage = try Stage(clip: "permissions", scene: "permissions", hour: 9)
        let alerts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts
        if alerts.firstMatch.waitForExistence(timeout: 8) {
            alerts.buttons["Allow"].firstMatch.tap()
        }
        stage.pause(1)
        stage.app.terminate()
    }

    /// Your whole day on one timeline, and when to leave.
    @MainActor
    func test01Today() throws {
        let stage = try Stage(clip: "today", scene: "today", hour: 7)
        try stage.need(stage.spot("Shuttle to work"), "the timeline")
        stage.still("s01-today-now")
        try stage.roll {
            stage.pause(2.2)
            stage.beat("timeline")
            stage.scroll(0.42, speed: 420)
            stage.pause(1.6)
            stage.beat("evening")
            stage.scroll(0.42, speed: 420)
            stage.pause(1.2)
        }
        stage.still("s09-today-planned")
    }

    /// Logs water from the + button, then checks off the last thing: a perfect day.
    @MainActor
    func test02Log() throws {
        let stage = try Stage(clip: "log", scene: "log", hour: 20)
        try stage.need(stage.spot("Day score"), "the day score")
        try stage.roll(hold: 2.6) {
            stage.pause(0.8)
            try stage.tapTab("Add", then: 1.1)
            try stage.tap(stage.button("Add 16 ounces"), "+16 oz", beat: "water", then: 1.1)
            try stage.tap(stage.button("Close"), "Close", beat: "close", then: 1.5)
            try stage.tap(stage.button("Mark Start the laundry done"), "the last check-off", beat: "last", then: 0.4)
            stage.beat("perfect")
            stage.pause(1.6)
        }
        stage.still("perfect-day")
    }

    /// Logs dinner from a saved recipe.
    @MainActor
    func test03Food() throws {
        let stage = try Stage(clip: "food", scene: "food", hour: 18)
        try stage.tapTab("Food")
        try stage.need(stage.spot("Log Dinner"), "the meals")
        try stage.roll(hold: 2) {
            stage.pause(1)
            try stage.tap(stage.spot("Log Dinner"), "+ next to Dinner", beat: "add", then: 0.7)
            try stage.tap(stage.button("Cooked"), "Cooked", beat: "cooked", then: 1.1)
            try stage.tap(stage.button("Chicken burrito bowls"), "the recipe", beat: "recipe", then: 1.8)
            try stage.tap(stage.button("Save dinner"), "Save dinner", beat: "save", then: 1.2)
            stage.beat("saved")
        }
        stage.still("s05-food-today")
    }

    /// Puts a recipe on the shopping list, checks things off and puts them away.
    @MainActor
    func test04Groceries() throws {
        let stage = try Stage(clip: "groceries", scene: "groceries", hour: 17)
        try stage.tapTab("Food")
        try stage.tap(stage.button("Groceries"), "Groceries")
        let recipe = stage.button("Chicken burrito bowls")
        try stage.need(recipe, "the recipe card")
        // The recipe at the top and the shopping list under it.
        for _ in 0..<6 where recipe.frame.midY > stage.app.frame.height * 0.34 { stage.scroll(0.2) }
        try stage.roll(hold: 1.8) {
            stage.pause(0.9)
            stage.beat("hold", at: CGPoint(x: recipe.frame.midX / stage.app.frame.width,
                                           y: recipe.frame.midY / stage.app.frame.height))
            recipe.press(forDuration: 0.9)
            stage.pause(0.6)
            try stage.tap(stage.button("Add ingredients to this trip"), "Add ingredients", beat: "ingredients", then: 1.5)
            stage.beat("list")
            for item in ["Chicken thighs", "Black beans", "Limes"] {
                try stage.tap(stage.button(item + ","), item, beat: "check", then: 0.45)
            }
            try stage.tap(stage.button("Put checked away"), "Put checked away", beat: "away", then: 1.2)
            stage.beat("kitchen")
            for _ in 0..<5 where !stage.spot("IN YOUR KITCHEN").isHittable { stage.scroll(-0.4, speed: 900) }
        }
    }

    /// Cook mode, with a timer.
    @MainActor
    func test05Cook() throws {
        let stage = try Stage(clip: "cook", scene: "cook", hour: 18)
        try stage.tapTab("Food")
        try stage.tap(stage.button("Recipes"), "Recipes")
        // With the comma, or "Rate Chicken burrito bowls" comes first.
        try stage.tap(stage.button("Chicken burrito bowls,"), "the recipe")
        try stage.need(stage.button("Start cooking"), "the recipe page")
        stage.pause(0.8)
        stage.still("s13-recipe")
        try stage.roll(hold: 1.8) {
            stage.pause(1.2)
            try stage.tap(stage.button("Start cooking"), "Start cooking", beat: "cook", then: 1.6)
            try stage.tap(stage.app.buttons["Next"].firstMatch, "Next", beat: "next", then: 1.3)
            try stage.tap(stage.button("Start 8 min timer"), "the timer", beat: "timer", then: 1.8)
            stage.still("s14-cook-mode")
        }
    }

    /// Starts Chest day and logs two sets, in whichever gym screen this build has.
    @MainActor
    func test06Gym() throws {
        let stage = try Stage(clip: "gym", scene: "gym", hour: 17)
        try stage.tapTab("Train")
        let start = stage.button("Start Chest")
        try stage.reveal(start, "Start Chest")
        try stage.roll(hold: 1.6) {
            stage.pause(1)
            try stage.tap(start, "Start Chest", beat: "begin", then: 1.6)
            if stage.spot("Set 1 of 3").exists {
                stage.look = "lift"
                try liftSet(stage, beat: "lift")
                stage.beat("rest")
                stage.pause(2.4)
                stage.still("s10-workout")
                try stage.tap(stage.button("Skip rest"), "Skip rest", beat: "skip", then: 0.9)
                try liftSet(stage, beat: "lift2")
                stage.pause(1)
                try stage.tap(stage.button("How to do Bench press"), "the moving figure", beat: "progress", then: 2.6)
            } else {
                try stage.tap(stage.button("Mark set done"), "the first set", beat: "set", then: 2.4)
                stage.beat("rest")
                stage.still("s10-workout")
                try stage.tap(stage.button("Mark set done"), "the second set", beat: "set2", then: 1.4)
                try stage.tap(stage.app.buttons["Bench press"].firstMatch, "Bench press", beat: "progress", then: 2.6)
            }
        }
    }

    /// The last set of the day, and what it added up to.
    @MainActor
    func test07GymDone() throws {
        let stage = try Stage(clip: "gymdone", scene: "gymdone", hour: 17)
        try stage.tapTab("Train", then: 1.5)
        let isLift = stage.spot("Set 3 of 3").exists
        stage.look = isLift ? "lift" : "classic"
        if !isLift { try stage.reveal(stage.button("Mark set done"), "the last set") }
        try stage.roll(hold: 2.4) {
            stage.pause(0.8)
            if isLift {
                try liftSet(stage, beat: "last")
                stage.beat("tower")
                stage.pause(3)
                stage.still("gym-total")
                let slide = try stage.need(stage.button("Finish workout"), "Slide to finish")
                let y = slide.frame.midY / stage.app.frame.height
                stage.beat("finish", at: CGPoint(x: 0.5, y: y))
                stage.drag(from: CGVector(dx: 0.12, dy: y), to: CGVector(dx: 0.93, dy: y), speed: 700, hold: 0.1)
                stage.pause(1.4)
            } else {
                try stage.tap(stage.button("Mark set done"), "the last set", beat: "last", then: 1.2)
                try stage.tap(stage.button("Finish workout"), "Finish workout", beat: "finish", then: 1.4)
            }
            stage.beat("summary")
        }
        stage.still("workout-summary")
    }

    /// The week so far, then the recap.
    @MainActor
    func test08Week() throws {
        let stage = try Stage(clip: "week", scene: "week", hour: 20, weekEndsToday: true)
        try stage.tapTab("Week")
        try stage.need(stage.button("Week recap"), "the Week tab")
        stage.still("week-tab")
        try stage.roll(hold: 1.4) {
            stage.pause(2)
            try stage.tap(stage.button("Week recap"), "Week recap", beat: "recap", then: 2.2)
            stage.still("s15-week-recap")
            for page in ["food", "gym"] {
                stage.beat("recap " + page, at: CGPoint(x: 0.5, y: 0.5))
                stage.app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.09)
                stage.pause(2)
            }
            stage.still("s16-recap-best")
        }
    }

    /// Pictures that no clip passes through. Nothing is recorded.
    @MainActor
    func test20Stills() throws {
        let kitchen = try Stage(clip: "stills", scene: "kitchen", hour: 17)
        try kitchen.tap(kitchen.button("Month"), "the calendar button", then: 1.4)
        kitchen.still("month")
        try kitchen.tap(kitchen.app.buttons["Done"].firstMatch, "Done")
        try kitchen.tapTab("Food")
        try kitchen.tap(kitchen.button("Groceries"), "Groceries", then: 1.2)
        kitchen.still("s06-kitchen")
        try kitchen.tapTab("Train")
        let lift = kitchen.button("Bench press,")
        try kitchen.tap(lift, "Bench press in Your lifts", then: 1.6)
        kitchen.still("s11-lift-progress")
    }

    // MARK: Daily Pro, for a second recording (`film.py --pro`)

    /// Types a day the way you'd say it, and lets the app plan it.
    @MainActor
    func test30Plan() throws {
        try XCTSkipUnless(isPro, "Needs film.py --pro.")
        let stage = try Stage(clip: "plan", scene: "plan", hour: 15)
        try stage.tapTab("Add")
        try stage.tap(stage.button("plan by voice"), "Say it", then: 1.2)
        let field = stage.app.descendants(matching: .any)
            .matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "e.g.")).firstMatch
        let box = field.waitForExistence(timeout: 3) ? field : stage.app.textViews.firstMatch
        try stage.need(box, "the text box").tap()
        stage.type("Coffee with Sam at 4, pick up a package, ")
        try stage.roll(hold: 1.8) {
            stage.type("then cook dinner at 7")
            stage.pause(0.6)
            try stage.tap(stage.button("Plan it"), "Plan it", beat: "plan", then: 0.5)
            try stage.need(stage.spot("Here's your plan"), "the plan", timeout: 40)
            stage.beat("planned")
            stage.pause(2)
            stage.still("s08-voice-plan")
            try stage.tap(stage.button("events to today"), "Add to today", beat: "added", then: 1.6)
        }
    }

    /// Describes a meal and gets an estimate.
    @MainActor
    func test31Estimate() throws {
        try XCTSkipUnless(isPro, "Needs film.py --pro.")
        let stage = try Stage(clip: "estimate", scene: "food", hour: 18)
        try stage.tapTab("Food")
        try stage.tap(stage.spot("Log Dinner"), "+ next to Dinner")
        try stage.tap(stage.button("Cooked"), "Cooked", then: 1.2)
        let field = stage.app.descendants(matching: .any)
            .matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "What did you eat")).firstMatch
        let box = field.waitForExistence(timeout: 3) ? field : stage.app.textViews.firstMatch
        try stage.need(box, "the meal's name").tap()
        try stage.roll(hold: 1.8) {
            stage.type("Salmon, rice and a big salad")
            try stage.tap(stage.button("Estimate"), "Estimate", beat: "estimate", then: 0.5)
            try stage.need(stage.spot("g protein"), "the estimate", timeout: 40)
            stage.beat("estimated")
            stage.pause(1.8)
            stage.still("s04-meal-estimate")
            try stage.tap(stage.button("Save dinner"), "Save dinner", beat: "save", then: 1.2)
        }
    }

    /// Dinner ideas from what's at home.
    @MainActor
    func test32Ideas() throws {
        try XCTSkipUnless(isPro, "Needs film.py --pro.")
        let stage = try Stage(clip: "ideas", scene: "kitchen", hour: 17)
        try stage.tapTab("Food")
        try stage.tap(stage.button("Groceries"), "Groceries")
        let ideas = stage.button("Ideas from my kitchen")
        try stage.reveal(ideas, "Ideas from my kitchen")
        try stage.roll(hold: 2) {
            try stage.tap(ideas, "Ideas from my kitchen", beat: "open", then: 1.2)
            try stage.tap(stage.button("Get ideas"), "Get ideas", beat: "ask", then: 0.5)
            try stage.need(stage.button("Different ideas"), "the ideas", timeout: 60)
            stage.beat("ideas")
            stage.pause(1)
            stage.scroll(0.25)
            stage.still("s07-dinner-ideas")
        }
    }

    // MARK: Gym redesign

    /// Lifts the weight to the target and lets go, which logs the set. The screen's touch area is 448 of the
    /// design's 760 points tall and the target is 226 of them up.
    @MainActor
    private func liftSet(_ stage: Stage, beat name: String) throws {
        let area = try stage.need(stage.spot("Bench press, Set"), "the bar")
        let frame = area.frame
        let height = stage.app.frame.height
        let from = (frame.minY + frame.height * 0.86) / height
        let to = from - frame.height * (226.0 / 448.0) / height
        stage.beat(name, at: CGPoint(x: 0.5, y: from))
        stage.drag(from: CGVector(dx: 0.5, dy: from), to: CGVector(dx: 0.5, dy: to), speed: 260, hold: 0.5)
        stage.pause(0.6)
    }
}
