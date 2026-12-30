import Foundation
#if os(iOS)
import ActivityKit
#endif
import AppIntents
import WidgetKit
import UserNotifications

/// The Lock Screen / Dynamic Island card for whatever you're doing right now.
/// (Live Activities are iPhone only; on the Mac the same content drives the menu bar.)
#if os(iOS)
struct NowAttributes: ActivityAttributes {
    typealias ContentState = NowContentState
}
#else
struct NowAttributes {
    typealias ContentState = NowContentState
}
#endif

struct NowContentState: Codable, Hashable {
    /// Timeline item id (dayKey|blockID), used by the Done button.
    var itemID: String
    var title: String
    var subtitle: String
    var symbol: String
    /// commute, gym, food, sleep, work, general
    var category: String
    var start: Date
    /// When it ends (or, when `isUpcoming`, when it starts).
    var end: Date
    /// Nothing is on right now; this is the next thing, counting down to its start.
    var isUpcoming: Bool
    var nextTitle: String?
    var nextSymbol: String?
    var nextStart: Date?
    /// Set while a pomodoro is paused: seconds left, shown instead of a running timer.
    var pausedRemaining: Double? = nil
    /// Set during a workout: the card shows the set you're on and logs it.
    var gym: GymCard? = nil
}

/// Starts, updates and ends the "Now" Live Activity from the shared timeline.
enum NowActivity {
    /// The item id used for a running pomodoro.
    static let focusItemID = "focus"
    /// Notification id for "pomodoro finished".
    static let focusNotificationID = "daily.focus.end"
    /// The item id used for the rest timer between sets.
    static let restItemID = "rest"
    /// Notification id for "rest is over".
    static let restNotificationID = "daily.rest.end"
    /// The item id used for a workout between rests.
    static let gymItemID = "workout"

    /// What the Live Activity should show, or nil when there's nothing on or coming up soon.
    static func content(for state: NowPlan.State, at date: Date,
                        focus: Pomodoro.Active? = nil,
                        rest: GymRest? = nil,
                        gym: GymLive? = nil) -> NowAttributes.ContentState? {
        // A workout has the card from the first set to the finish.
        if let gym, gym.isLive(at: date) {
            let focusOn = focus.map { $0.isPaused || $0.end > date } ?? false
            // The result makes way for a pomodoro you start afterwards.
            if gym.finish == nil || !focusOn { return gymContent(gym, rest: rest, at: date) }
        }
        // Resting between sets takes over the card (you're at the gym, not in a pomodoro).
        if let rest, !rest.isPaused, rest.end > date {
            return NowAttributes.ContentState(
                itemID: restItemID, title: "Rest", subtitle: rest.workout,
                symbol: "timer", category: "gym",
                start: rest.start, end: rest.end, isUpcoming: false,
                nextTitle: rest.next.isEmpty ? nil : rest.next, nextSymbol: "dumbbell.fill",
                nextStart: rest.next.isEmpty ? nil : rest.end)
        }
        // A running pomodoro takes over the card.
        if let focus, focus.isPaused || focus.end > date {
            let label = focus.label.trimmingCharacters(in: .whitespaces)
            let next = Pomodoro.next(after: focus.phase, round: focus.round, settings: Pomodoro.Settings.load())
            return NowAttributes.ContentState(
                itemID: focusItemID,
                title: focus.phase == .focus ? (label.isEmpty ? "Focus" : label) : focus.phase.title,
                subtitle: focus.phase == .focus ? "Pomodoro · round \(focus.round)" : "Pomodoro break",
                symbol: focus.phase.symbol, category: focus.phase == .focus ? "focus" : "break",
                start: focus.virtualStart, end: focus.end, isUpcoming: false,
                nextTitle: next.phase.title, nextSymbol: next.phase.symbol, nextStart: focus.end,
                pausedRemaining: focus.pausedRemaining)
        }
        if let current = state.current {
            return NowAttributes.ContentState(
                itemID: current.id, title: clip(current.title), subtitle: clip(current.subtitle),
                symbol: current.symbol, category: current.category,
                start: current.start, end: NowPlan.end(of: current), isUpcoming: false,
                nextTitle: state.next.map { clip($0.title) }, nextSymbol: state.next?.symbol, nextStart: state.next?.start)
        }
        if let next = state.next, next.start.timeIntervalSince(date) <= NowPlan.upcomingWindow {
            return NowAttributes.ContentState(
                itemID: next.id, title: clip(next.title), subtitle: clip(next.subtitle),
                symbol: next.symbol, category: next.category,
                start: next.start.addingTimeInterval(-NowPlan.upcomingWindow), end: next.start, isUpcoming: true,
                nextTitle: nil, nextSymbol: nil, nextStart: nil)
        }
        return nil
    }

    /// A long note would push the card past the 4 KB a Live Activity may hold, and it wouldn't show at all.
    private static func clip(_ text: String) -> String { String(text.prefix(160)) }

    private static func gymContent(_ gym: GymLive, rest: GymRest?, at date: Date) -> NowAttributes.ContentState {
        let card = GymCard(live: gym, rest: rest, at: date)
        if card.phase == .rest, let rest {
            return NowAttributes.ContentState(
                itemID: restItemID, title: "Rest", subtitle: gym.workout, symbol: "timer", category: "gym",
                start: rest.start, end: rest.end, isUpcoming: false,
                nextTitle: gym.nextLabel, nextSymbol: "dumbbell.fill", nextStart: rest.end,
                pausedRemaining: rest.pausedRemaining, gym: card)
        }
        let end = gym.finish.map { $0.at.addingTimeInterval(GymLive.resultTime) }
            ?? gym.updated.addingTimeInterval(GymLive.expiry)
        return NowAttributes.ContentState(
            itemID: gymItemID, title: card.exercise.isEmpty ? gym.workout : card.exercise, subtitle: gym.workout,
            symbol: card.symbol, category: "gym",
            start: gym.session, end: end, isUpcoming: false,
            nextTitle: nil, nextSymbol: nil, nextStart: nil, gym: card)
    }

    #if os(iOS)
    static var isRunning: Bool { !Activity<NowAttributes>.activities.isEmpty }

    /// Brings the Live Activity in line with the timeline. Call whenever the timeline or check-offs change.
    @MainActor
    static func sync(at date: Date = Date()) async {
        let activities = Activity<NowAttributes>.activities
        guard SharedStore.nowActivityEnabled,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              let state = content(for: NowPlan.state(at: date, items: SharedStore.currentItems()), at: date,
                                  focus: SharedStore.activeFocus, rest: SharedStore.activeRest,
                                  gym: SharedStore.activeGym) else {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        // Once it ends, the card switches to "up next" by itself (see the widget's stale view).
        let content = ActivityContent(state: state, staleDate: state.pausedRemaining == nil ? state.end : nil)
        if let first = activities.first {
            if first.content.state != state { await first.update(content) }
            for extra in activities.dropFirst() { await extra.end(nil, dismissalPolicy: .immediate) }
        } else {
            _ = try? Activity.request(attributes: NowAttributes(), content: content, pushType: nil)
        }
    }
    #else
    static var isRunning: Bool { false }
    static func sync(at date: Date = Date()) async {}
    #endif
}

#if os(iOS)

/// "Done" on the Lock Screen card: checks the item off and moves the card on to what's next.
struct NowDoneIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Done"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Item")
    var itemID: String

    init() {}

    init(itemID: String) {
        self.itemID = itemID
    }

    func perform() async throws -> some IntentResult {
        if itemID == NowActivity.restItemID {
            SharedStore.activeRest = nil
            RestNotice.cancel()
            await MainActor.run { NotificationCenter.default.post(name: .gymLiveChanged, object: nil) }
        } else if itemID == NowActivity.focusItemID {
            SharedStore.stopFocusFromLockScreen()
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [NowActivity.focusNotificationID])
        } else if SharedStore.currentItems().first(where: { $0.id == itemID })?.done == false {
            SharedStore.togglePendingCheck(itemID)
        }
        await NowActivity.sync()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// "Refresh" on a finished Lock Screen card: moves it on to whatever is happening now.
struct NowRefreshIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Update"
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await NowActivity.sync()
        return .result()
    }
}
#endif
