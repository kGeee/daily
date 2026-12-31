import Foundation
import WidgetKit

/// Starts, stretches and ends the rest timer between sets, and keeps the Lock Screen card and the
/// "rest is over" notification in step with it.
@MainActor
enum RestController {
    static func start(seconds: Int, next: String?, workout: String, at now: Date = Date()) {
        let rest = GymRest(start: now, end: now.addingTimeInterval(Double(max(seconds, 1))),
                           next: next ?? "", workout: workout)
        save(rest, at: now)
    }

    /// Adds time to the running rest.
    static func extend(by seconds: Int, at now: Date = Date()) {
        guard let rest = SharedStore.activeRest, rest.isRunning(at: now) else { return }
        setRemaining(rest.remaining(at: now) + Double(seconds), at: now)
    }

    /// Makes the running rest end this many seconds from now (dragging the rest line).
    static func setRemaining(_ seconds: Double, at now: Date = Date()) {
        guard var rest = SharedStore.activeRest, rest.isRunning(at: now) else { return }
        rest.setRemaining(max(seconds, 1), at: now)
        save(rest, at: now)
    }

    static func pause(at now: Date = Date()) {
        guard var rest = SharedStore.activeRest, rest.isRunning(at: now) else { return }
        rest.pause(at: now)
        save(rest, at: now)
    }

    static func resume(at now: Date = Date()) {
        guard var rest = SharedStore.activeRest, rest.isPaused else { return }
        rest.resume(at: now)
        save(rest, at: now)
    }

    /// Ends the rest now (Skip, or the workout finished).
    static func stop() {
        guard SharedStore.activeRest != nil else { return }
        SharedStore.activeRest = nil
        RestNotice.cancel()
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

    private static func save(_ rest: GymRest, at now: Date) {
        SharedStore.activeRest = rest
        Task { await RestNotice.schedule(rest, at: now) }
        refresh()
    }

    private static func refresh() {
        Task { await NowActivity.sync() }
        WidgetCenter.shared.reloadTimelines(ofKind: "Now")
    }
}
