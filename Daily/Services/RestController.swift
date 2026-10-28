import Foundation
import UserNotifications
import WidgetKit

/// Starts, stretches and ends the rest timer between sets, and keeps the Lock Screen card and the
/// "rest is over" notification in step with it.
@MainActor
enum RestController {
    static func start(seconds: Int, next: String?, workout: String, at now: Date = Date()) {
        let rest = GymRest(start: now, end: now.addingTimeInterval(Double(max(seconds, 1))),
                           next: next ?? "", workout: workout)
        SharedStore.activeRest = rest
        schedule(rest, at: now)
        refresh()
    }

    /// Adds time to the running rest.
    static func extend(by seconds: Int, at now: Date = Date()) {
        guard var rest = SharedStore.activeRest, rest.isRunning(at: now) else { return }
        rest.end = rest.end.addingTimeInterval(Double(seconds))
        SharedStore.activeRest = rest
        schedule(rest, at: now)
        refresh()
    }

    /// Ends the rest now (Skip, or the workout finished).
    static func stop() {
        guard SharedStore.activeRest != nil else { return }
        SharedStore.activeRest = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [NowActivity.restNotificationID])
        refresh()
    }

    /// Clears a rest that has run out. Returns true if it did.
    @discardableResult
    static func settle(at now: Date = Date()) -> Bool {
        guard let rest = SharedStore.activeRest, !rest.isRunning(at: now) else { return false }
        SharedStore.activeRest = nil
        refresh()
        return true
    }

    private static func refresh() {
        Task { await NowActivity.sync() }
        WidgetCenter.shared.reloadTimelines(ofKind: "Now")
    }

    private static func schedule(_ rest: GymRest, at now: Date) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [NowActivity.restNotificationID])
        let seconds = rest.end.timeIntervalSince(now)
        guard seconds >= 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rest's up"
        content.body = rest.next.isEmpty ? "Time for your next set." : "Next: \(rest.next)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: NowActivity.restNotificationID, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            try? await center.add(request)
        }
    }
}
