#if DEBUG && os(iOS) && targetEnvironment(simulator)
import SwiftUI
import SwiftData
import UIKit
import UIKit.UIGestureRecognizerSubclass
import UserNotifications

/// Sample data and visible touches for filming the app in the Simulator (see `video/README.md`).
/// Only Debug builds for the Simulator contain this file's code, and it does nothing unless the app is
/// launched with `DAILY_DEMO` set to a scene, which only the `DailyFilm` UI tests do. The database is in
/// memory, and the settings it clears are the test Simulator's own.
enum DemoMode {
    /// What the app looks like when a clip starts.
    enum Scene: String {
        /// Asks for notifications once, so no alert shows up in a clip.
        case permissions
        case today, log, food, groceries, kitchen, cook, gym, gymdone, week, plan
    }

    static let scene = ProcessInfo.processInfo.environment["DAILY_DEMO"].flatMap(Scene.init(rawValue:))
    static var isOn: Bool { scene != nil }

    /// Call first thing at launch, before any view reads a setting.
    static func prepare() {
        guard let scene else { return }
        if let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        SharedStore.defaults.removePersistentDomain(forName: SharedStore.groupID)
        SharedStore.nowActivityEnabled = false

        let now = minutes(of: Date())
        Setup.apply(answers(scene, now: now))
        let defaults = UserDefaults.standard
        defaults.set(12 * 60 + 15, forKey: Pref.lunch)
        defaults.set(19 * 60, forKey: Pref.dinner)
        defaults.set(60, forKey: "pref.restSeconds")
        // The confetti for a perfect day belongs to the clip that earns it.
        if scene != .log { defaults.set(true, forKey: "celebrated." + DayKey.of(Date())) }

        // Pro clips: the tester key counts as your own key here, so no purchase is needed. `film.py --pro`
        // sets DAILY_DEMO_AI, and that's when sample text goes to Claude.
        if ProcessInfo.processInfo.environment["DAILY_DEMO_AI"] == "1", let key = AIKey.tester {
            Keychain.save(key)
            AIConsent.given = true
        }

        Task { @MainActor in
            TouchDots.shared.start()
            if scene == .permissions {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            }
        }
    }

    /// The app's database for a demo launch: in memory, already filled.
    static func container(for schema: Schema) -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            if let scene { DemoData(scene: scene, context: context).fill() }
            try context.save()
            return container
        } catch {
            fatalError("Couldn't make the sample database: \(error)")
        }
    }

    static func minutes(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// A made-up week: a shuttle to work, the gym after work three days, weekends off.
    private static func answers(_ scene: Scene, now: Int) -> SetupAnswers {
        var a = SetupAnswers()
        a.wake = 6 * 60 + 45
        a.workStart = 9 * 60
        a.workEnd = 17 * 60
        a.modes = [.shuttle]
        a.shuttleOut = 8 * 60
        a.shuttleHome = 17 * 60 + 15
        a.shuttleRide = 35
        a.shuttleStop = "Main St stop"
        a.walkToStop = 8
        a.goals = [.commute, .cook]
        a.gym = true
        a.gymMode = .shuttle
        a.gymHome = .shuttle
        a.gymLeave = 17 * 60
        a.gymTravel = 10
        a.workoutLength = 65
        a.bodyWeight = 170
        a.week = ["gym", "shuttle", "gym", "shuttle", "gym", DayPlanner.off, DayPlanner.off]
        if scene == .today {
            // The shuttle is always about 25 minutes away, so there's time left before you have to go.
            a.shuttleOut = (now + 27) / 5 * 5
            a.wake = max(a.shuttleOut - 80, 5 * 60)
            a.workStart = max(9 * 60, (a.shuttleOut + a.shuttleRide + 14) / 15 * 15)
        }
        return a
    }
}

/// Fills the sample database: eight weeks of meals, water, check-offs and workouts, then today.
private struct DemoData {
    let scene: DemoMode.Scene
    let context: ModelContext
    private let cal = Calendar.current
    private let now = Date()

    private static let bowl = "Chicken burrito bowls"

    private var today: Date { cal.startOfDay(for: now) }
    private var pattern: String { UserDefaults.standard.string(forKey: "weekPattern") ?? "" }

    private func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: today) ?? today }
    private func at(_ minutes: Int, _ day: Date) -> Date { ClockTime(minutes: minutes).on(day) }

    func fill() {
        guard scene != .permissions else { return }
        recipes()
        kitchen()
        for (order, starter) in WorkoutTemplate.starters.enumerated() {
            context.insert(WorkoutTemplate(name: starter.name, order: order, exercises: starter.exercises,
                                           isCardio: starter.isCardio))
        }
        // Today is a gym day whatever the weekday, so every clip has the same kind of day.
        let override = DayTypeOverride(dayKey: DayKey.of(today), typeRaw: "gym")
        context.insert(override)
        let planner = DayPlanner(pattern: pattern, overrides: [override])
        history(planner)
        todaySoFar(planner)
        if scene == .gymdone { almostDoneWorkout() }
    }

    // MARK: Food

    private func recipes() {
        func add(_ name: String, _ minutesAgo: Double, servings: Int, note: String, ingredients: [String], steps: [String],
                 macros: (Int, Int, Int, Int)) {
            let recipe = Recipe(name: name, servings: servings, slot: .dinner, note: note,
                                ingredients: ingredients.joined(separator: "\n"))
            recipe.stepsRaw = steps.joined(separator: "\n")
            recipe.caloriesPerServing = macros.0
            recipe.proteinPerServing = macros.1
            recipe.carbsPerServing = macros.2
            recipe.fatPerServing = macros.3
            recipe.createdAt = now.addingTimeInterval(-minutesAgo * 60)
            context.insert(recipe)
        }
        add(Self.bowl, 300, servings: 4, note: "Reheats well",
            ingredients: ["2 lb chicken thighs", "1 can black beans", "2 cups brown rice", "2 limes", "1 bunch cilantro"],
            steps: ["Rub the chicken with chili powder, cumin and salt.",
                    "Sear the chicken for 8 minutes, turning once.",
                    "Simmer the beans with a squeeze of lime for 5 minutes.",
                    "Slice the chicken and build the bowls over rice."],
            macros: (620, 44, 68, 18))
        add("Sheet-pan salmon", 200, servings: 2, note: "One pan",
            ingredients: ["2 salmon fillets", "1 lb broccoli", "1 lemon"],
            steps: ["Heat the oven to 425.", "Roast the salmon and broccoli for 14 minutes."],
            macros: (540, 41, 22, 31))
        add("Turkey chili", 100, servings: 6, note: "Freezes well",
            ingredients: ["2 lb ground turkey", "2 cans kidney beans", "1 can crushed tomatoes", "1 onion"],
            steps: ["Brown the turkey and onion for 10 minutes.", "Add everything else and simmer for 40 minutes."],
            macros: (430, 38, 34, 14))
    }

    private func kitchen() {
        func add(_ name: String, _ quantity: String, _ place: FridgePlace, daysAgo: Int = 1, leftover: Bool = false) {
            context.insert(FridgeItem(name: name, quantity: quantity, place: place, isLeftover: leftover,
                                      addedAt: day(-daysAgo)))
        }
        add("Eggs", "8", .fridge)
        add("Greek yogurt", "1 tub", .fridge)
        if scene == .kitchen {
            add("Spinach", "1 bag", .fridge, daysAgo: 4)
            add("Chicken thighs", "1 lb", .fridge, daysAgo: 2)
            add("Turkey chili", "2 bowls", .fridge, daysAgo: 1, leftover: true)
            add("Salmon", "2 fillets", .freezer, daysAgo: 6)
        }
        if scene == .groceries {
            for (name, quantity, section) in [("Bananas", "6", "Produce"), ("Oat milk", "1", "Dairy")] {
                context.insert(GroceryItem(name: name, quantity: quantity, section: section, trip: 1))
            }
        }
    }

    private struct Meal {
        let slot: MealSlot, minutes: Int, name: String, source: MealSource, macros: (Int, Int, Int, Int)
    }

    private static let meals: [Meal] = [
        Meal(slot: .breakfast, minutes: 7 * 60 + 20, name: "Eggs and toast", source: .cooked, macros: (430, 30, 34, 18)),
        Meal(slot: .lunch, minutes: 12 * 60 + 20, name: "Turkey chili", source: .prepped, macros: (520, 46, 41, 17)),
        Meal(slot: .snack, minutes: 15 * 60 + 30, name: "Greek yogurt and berries", source: .cooked, macros: (210, 20, 22, 4)),
        Meal(slot: .dinner, minutes: 19 * 60 + 10, name: bowl, source: .cooked, macros: (620, 44, 68, 18))
    ]

    private func log(_ meal: Meal, on day: Date, eatingOut: Bool = false) {
        context.insert(FoodEntry(date: at(meal.minutes, day), slot: meal.slot, name: eatingOut ? "Tacos" : meal.name,
                                 source: eatingOut ? .out : meal.source, calories: meal.macros.0, protein: meal.macros.1,
                                 carbs: meal.macros.2, fat: meal.macros.3))
    }

    // MARK: The past weeks

    private func history(_ planner: DayPlanner) {
        var workoutsBack = 0
        for back in 1...55 {
            let d = day(-back)
            for meal in Self.meals { log(meal, on: d, eatingOut: meal.slot == .dinner && back % 7 == 4) }
            // Good weeks, not perfect ones: two days in seven fall short on water.
            let missed = back % 7 == 3 || back % 7 == 5
            for (index, ounces) in [24, 24, 24, missed ? 8 : 32].enumerated() {
                context.insert(WaterEntry(date: at(8 * 60 + index * 200, d), ounces: ounces))
            }
            check(planner.blocks(for: d, lunchNote: nil, dinnerNote: nil), on: d)
            if planner.type(for: d)?.rawValue == "gym" {
                pastWorkout(on: d, back: workoutsBack)
                workoutsBack += 1
            }
        }
    }

    private func check(_ blocks: [TimelineBlock], on day: Date) {
        for block in blocks {
            context.insert(BlockCheck(dayKey: DayKey.of(day), blockID: block.id))
        }
    }

    /// Where each lift is now; earlier workouts step down from here.
    private static let tops: [String: Double] = [
        "Bench press": 135, "Incline dumbbell press": 50, "Cable fly": 35, "Tricep pushdown": 50,
        "Lat pulldown": 120, "Seated cable row": 110, "One-arm dumbbell row": 55, "Face pull": 40, "Bicep curl": 30,
        "Squat": 185, "Romanian deadlift": 155, "Leg press": 270, "Calf raise": 120
    ]

    /// `back` counts gym days from the latest. That one is a Back day, so Chest is next.
    /// `isBest` is a workout 5 lb over the last one, for the "new best" on the recap.
    private func pastWorkout(on day: Date, back: Int, isBest: Bool = false) {
        let name = ["Back", "Legs", "Chest"][back % 3]
        guard let starter = WorkoutTemplate.starters.first(where: { $0.name == name }) else { return }
        let start = at(17 * 60 + 12, day)
        let session = WorkoutSession(templateName: name, exercises: starter.exercises)
        session.date = start
        context.insert(session)
        // Reps climb 8, 9, 10, then the weight goes up: the rule the app's targets use.
        let round = back / 3
        let reps = isBest ? 8 : 10 - round % 3
        for (e, exercise) in starter.exercises.enumerated() {
            let top = Self.tops[exercise] ?? 40
            let step: Double = top < 50 ? 2.5 : 5
            let weight = isBest ? top + step : max(top - Double(round / 3) * step, 5)
            for index in 0..<3 {
                add(exercise, index, weight, reps, to: session, at: start.addingTimeInterval(Double(e * 3 + index) * 210), done: true)
            }
        }
        session.finishedAt = start.addingTimeInterval(52 * 60)
        session.caloriesBurned = 240 + (back * 17) % 60
    }

    private func add(_ exercise: String, _ index: Int, _ weight: Double, _ reps: Int, to session: WorkoutSession,
                     at date: Date, done: Bool) {
        let set = SetLog(exercise: exercise, index: index, weight: weight, reps: reps)
        set.isDone = done
        set.date = date
        context.insert(set)
        set.session = session
    }

    // MARK: Today

    private func todaySoFar(_ planner: DayPlanner) {
        let minute = DemoMode.minutes(of: now)
        var events = [
            CustomEvent(title: "Team standup", start: at(10 * 60, today), durationMinutes: 15, kind: .work,
                        repeats: .none, remind: false),
            CustomEvent(title: "Call the dentist", start: at(13 * 60 + 30, today), durationMinutes: 15, kind: .general,
                        repeats: .none, remind: false)
        ]
        let isOver = scene == .log || scene == .week
        if isOver {
            events.append(CustomEvent(title: "Start the laundry", start: at(19 * 60 + 45, today), durationMinutes: 20,
                                      kind: .general, repeats: .none, remind: false))
        }
        for event in events { context.insert(event) }
        if scene == .kitchen {
            // Only the month's picture shows other days.
            let month: [(day: Int, title: String, hour: Int, kind: EventKind)] = [
                (-11, "Dentist", 9, .general), (-6, "Dinner with Sam", 19, .food), (-4, "Oil change", 11, .general),
                (2, "Design review", 14, .work), (3, "Climbing with Alex", 18, .gym), (6, "Book club", 19, .general),
                (9, "Flight to Seattle", 8, .commute), (12, "Farmers market", 10, .food)
            ]
            for plan in month {
                guard let day = Calendar.current.date(byAdding: .day, value: plan.day, to: today) else { continue }
                context.insert(CustomEvent(title: plan.title, start: at(plan.hour * 60, day), durationMinutes: 60,
                                           kind: plan.kind, repeats: .none, remind: false))
            }
        }

        for meal in Self.meals where isOver || (meal.minutes < minute && meal.slot != .dinner) { log(meal, on: today) }
        // The log clip starts 16 oz short of the 100 oz goal.
        let water = scene == .week ? [32, 32, 40] : (scene == .log ? [24, 32, 32] : [24, 16])
        for (index, ounces) in water.enumerated() {
            let when = min(8 * 60 + index * 190, max(minute - 20, 0))
            context.insert(WaterEntry(date: at(when, today), ounces: ounces))
        }
        let blocks = planner.blocks(for: today, lunchNote: nil, dinnerNote: nil, events: events)
        switch scene {
        case .week:
            check(blocks, on: today)
        case .log:
            check(blocks.filter { $0.title != "Start the laundry" && $0.id != "wind" }, on: today)
        default:
            check(blocks.filter { ($0.end ?? $0.start.addingTimeInterval(1800)) <= now }, on: today)
        }
        if isOver { pastWorkout(on: today, back: 2, isBest: true) }
    }

    /// A Chest day with one bench set to go, 5 lb over the last one.
    private func almostDoneWorkout() {
        let exercises = ["Incline dumbbell press", "Cable fly", "Tricep pushdown", "Bench press"]
        let session = WorkoutSession(templateName: "Chest", exercises: exercises)
        let start = now.addingTimeInterval(-47 * 60)
        session.date = start
        context.insert(session)
        for (e, exercise) in exercises.enumerated() {
            let top = Self.tops[exercise] ?? 40
            for index in 0..<3 {
                add(exercise, index, top + (top < 50 ? 2.5 : 5), 8, to: session,
                    at: start.addingTimeInterval(Double(e * 3 + index + 1) * 220), done: !(e == 3 && index == 2))
            }
        }
    }
}

/// Draws a dot under every touch, because Simulator recordings don't show the pointer.
@MainActor
final class TouchDots: NSObject, UIGestureRecognizerDelegate {
    static let shared = TouchDots()
    private var watched = Set<ObjectIdentifier>()
    private var observer: NSObjectProtocol?

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIWindow.didBecomeVisibleNotification, object: nil,
                                                          queue: .main) { _ in
            Task { @MainActor in TouchDots.shared.watchWindows() }
        }
        watchWindows()
    }

    private func watchWindows() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where watched.insert(ObjectIdentifier(window)).inserted {
                let watcher = TouchWatcher(target: nil, action: nil)
                watcher.cancelsTouchesInView = false
                watcher.delaysTouchesBegan = false
                watcher.delaysTouchesEnded = false
                watcher.delegate = self
                window.addGestureRecognizer(watcher)
            }
        }
    }

    nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                       shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Follows touches without ever claiming them.
private final class TouchWatcher: UIGestureRecognizer {
    private var dots: [ObjectIdentifier: UIView] = [:]

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let window = view else { return }
        for touch in touches {
            let dot = UIView(frame: CGRect(x: 0, y: 0, width: 46, height: 46))
            dot.isUserInteractionEnabled = false
            dot.backgroundColor = UIColor(white: 0.1, alpha: 0.28)
            dot.layer.cornerRadius = 23
            dot.layer.borderWidth = 2.5
            dot.layer.borderColor = UIColor(white: 1, alpha: 0.9).cgColor
            dot.layer.zPosition = 10_000
            dot.center = touch.location(in: window)
            window.addSubview(dot)
            dot.transform = CGAffineTransform(scaleX: 1.5, y: 1.5)
            UIView.animate(withDuration: 0.12) { dot.transform = .identity }
            dots[ObjectIdentifier(touch)] = dot
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let window = view else { return }
        for touch in touches { dots[ObjectIdentifier(touch)]?.center = touch.location(in: window) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }

    private func lift(_ touches: Set<UITouch>) {
        for touch in touches {
            guard let dot = dots.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            UIView.animate(withDuration: 0.3, delay: 0.08) {
                dot.alpha = 0
                dot.transform = CGAffineTransform(scaleX: 1.35, y: 1.35)
            } completion: { _ in dot.removeFromSuperview() }
        }
        if dots.isEmpty { state = .failed }
    }
}
#endif
