import Foundation
import SwiftData
import WidgetKit
#if os(iOS)
import ActivityKit
#endif

/// Keeps widgets and the lock-screen countdown in step with the app's data.
enum WidgetSync {
    @MainActor
    static func update(planner: DayPlanner, food: [FoodEntry], water: [WaterEntry], plans: [MealPlan],
                       checks: [BlockCheck] = [], events: [CustomEvent] = []) {
        let cal = Calendar.current
        let now = Date()
        var snapshot = SharedStore.Snapshot()
        snapshot.dayKey = SharedStore.todayKey(now)
        snapshot.dayType = planner.type(for: now)?.title

        var departures: [SharedStore.Departure] = []
        for offset in 0..<3 {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) else { continue }
            let trips = planner.type(for: day).map {
                OneCommute.trips(for: Routines.steps(for: $0), overrides: Routines.overrides(for: DayKey.of(day)))
            } ?? []
            for block in planner.blocks(for: day, lunchNote: nil, dinnerNote: nil) where block.isDeparture && block.start > now {
                let leaveBy = block.leaveBy ?? block.start
                let trip = trips.first { trip in trip.legs.contains { $0.id == block.id } }
                departures.append(SharedStore.Departure(
                    title: block.title,
                    subtitle: "Leave by " + leaveBy.formatted(date: .omitted, time: .shortened),
                    start: block.start, leaveBy: leaveBy, isEstimate: block.isEstimate, symbol: block.symbol,
                    arrives: trip?.arrives.map { OneCommute.date($0, on: day) }, goesHome: trip.map { $0.way == .home }))
            }
        }
        snapshot.departures = departures

        // The next few things on your timeline, across today and the next two days.
        snapshot.items = Array(timelineItems(planner: planner, plans: plans, checks: checks, events: events, now: now).prefix(16))
        snapshot.slices = sliceChanges(planner: planner, now: now)

        let todaysFood = food.filter { cal.isDateInToday($0.date) }
        snapshot.calories = todaysFood.compactMap { $0.calories }.reduce(0, +)
        snapshot.protein = todaysFood.compactMap { $0.protein }.reduce(0, +)
        snapshot.calorieGoal = MySchedule.calorieGoal
        snapshot.proteinGoal = MySchedule.proteinGoal
        snapshot.waterOz = water.filter { cal.isDateInToday($0.date) }.reduce(0) { $0 + $1.ounces }
        snapshot.waterGoal = MySchedule.waterGoalOz
        snapshot.meals = plans.filter { $0.dayKey == snapshot.dayKey }
            .sorted { $0.slotRaw < $1.slotRaw }
            .map { $0.slot.title + ": " + $0.title }

        SharedStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        Task { await NowActivity.sync() }
    }

    /// Timeline blocks that haven't finished yet, from `now` across `days` days, as shareable items.
    @MainActor
    static func timelineItems(planner: DayPlanner, plans: [MealPlan], checks: [BlockCheck],
                              events: [CustomEvent], now: Date = Date(), days: Int = 3) -> [SharedStore.Item] {
        let cal = Calendar.current
        let done = Set(checks.map { $0.dayKey + "|" + $0.blockID })
        var items: [SharedStore.Item] = []
        for offset in 0..<days {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) else { continue }
            let key = DayKey.of(day)
            let lunch = plans.first { $0.dayKey == key && $0.slot == .lunch }.map { "Planned: " + $0.title }
            let dinner = plans.first { $0.dayKey == key && $0.slot == .dinner }.map { "Planned: " + $0.title }
            let dishes = plans.filter { $0.dayKey == key }
            for block in planner.blocks(for: day, lunchNote: lunch, dinnerNote: dinner, events: events, calendar: true) {
                var item = SharedStore.Item(blockID: block.id, dayKey: key, title: block.title, subtitle: block.subtitle,
                                            start: block.start, end: block.end, symbol: block.symbol,
                                            category: categoryKey(block.category),
                                            done: done.contains(key + "|" + block.id))
                if let slot = OneThing.mealSlot(of: block.id), let plan = dishes.first(where: { $0.slot == slot }) {
                    item.dish = plan.isEatingOut ? "Eating out" : plan.title
                    item.art = plan.isEatingOut ? nil : SpotArt.dish(for: Leftovers.dish(from: plan.title))
                }
                if NowPlan.end(of: item) > now { items.append(item) }
            }
        }
        return items
    }

    /// The moments `OneThing.slice` moves on, so the widget's wheel can turn while the app is closed.
    /// A slice that's skipped over puts its moment in twice: the count of moments so far is the slice.
    private static func sliceChanges(planner: DayPlanner, now: Date) -> [Date] {
        let cal = Calendar.current
        var changes: [Date] = []
        for offset in 0..<2 {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) else { continue }
            let blocks = planner.blocks(for: day, lunchNote: nil, dinnerNote: nil)
            let work = blocks.first { $0.category == .work }?.start ?? MySchedule.workStart.on(day)
            let workout = blocks.first { $0.category == .gym }.map { (start: $0.start, end: OneThing.end(of: $0)) }
            let lunch = MySchedule.lunch.on(day), dinner = MySchedule.dinner.on(day)
            var slice = 0
            for minute in 0..<1440 {
                let at = day.addingTimeInterval(Double(minute * 60))
                let next = OneThing.slice(at: at, workStart: work, lunch: lunch, dinner: dinner, workout: workout, finished: false)
                while slice < next {
                    changes.append(at)
                    slice += 1
                }
            }
        }
        return changes
    }

    private static func categoryKey(_ category: BlockCategory) -> String {
        switch category {
        case .commute: return "commute"
        case .gym: return "gym"
        case .food: return "food"
        case .sleep: return "sleep"
        case .work: return "work"
        case .general: return "general"
        }
    }

    /// Applies check-offs tapped on the timeline widget.
    @MainActor
    static func mergePendingChecks(into context: ModelContext, existing: [BlockCheck]) {
        for itemID in SharedStore.takePendingChecks() {
            let parts = itemID.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            if let check = existing.first(where: { $0.dayKey == parts[0] && $0.blockID == parts[1] }) {
                context.delete(check)
            } else {
                context.insert(BlockCheck(dayKey: parts[0], blockID: parts[1]))
            }
        }
    }

    /// Adds water logged from the widget into the app's history.
    @MainActor
    static func mergePendingWater(into context: ModelContext) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for entry in SharedStore.takePendingWater() {
            let date: Date
            if entry.dayKey == SharedStore.todayKey() {
                date = Date()
            } else if let day = formatter.date(from: entry.dayKey) {
                date = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
            } else {
                date = Date()
            }
            context.insert(WaterEntry(date: date, ounces: entry.ounces))
        }
    }

    // MARK: Live Activity (iPhone only)

    #if os(iOS)
    static var canShowLiveActivities: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    static func startCountdown(title: String, subtitle: String, departure: Date, leaveBy: Date, symbol: String) async {
        guard canShowLiveActivities else { return }
        for activity in Activity<DepartureAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        let state = DepartureAttributes.ContentState(title: title, subtitle: subtitle,
                                                     departure: departure, leaveBy: leaveBy, symbol: symbol)
        let content = ActivityContent(state: state, staleDate: departure.addingTimeInterval(10 * 60))
        _ = try? Activity.request(attributes: DepartureAttributes(), content: content, pushType: nil)
    }

    static func endFinishedCountdowns() async {
        for activity in Activity<DepartureAttributes>.activities
        where activity.content.state.departure < Date().addingTimeInterval(-5 * 60) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
    #else
    static var canShowLiveActivities: Bool { false }
    static func startCountdown(title: String, subtitle: String, departure: Date, leaveBy: Date, symbol: String) async {}
    static func endFinishedCountdowns() async {}
    #endif
}
