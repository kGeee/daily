import Foundation
import UserNotifications

/// The "Rest's up" notification. Shared, because both the app and the Lock Screen buttons start rests.
enum RestNotice {
    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [NowActivity.restNotificationID])
    }

    /// Replaces the scheduled notification with one for this rest (none while it's paused).
    static func schedule(_ rest: GymRest, at now: Date = Date()) async {
        cancel()
        let seconds = rest.end.timeIntervalSince(now)
        guard !rest.isPaused, seconds >= 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rest's up"
        content.body = rest.next.isEmpty ? "Time for your next set." : "Next: \(rest.next)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: NowActivity.restNotificationID, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        // It may have been skipped or changed while the permission question was up.
        guard SharedStore.activeRest == rest else { return }
        try? await center.add(request)
    }
}
