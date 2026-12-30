import Foundation
import AppIntents
import WidgetKit

extension Notification.Name {
    /// A Lock Screen button changed the workout; an open workout screen picks it up.
    static let gymLiveChanged = Notification.Name("daily.gymLiveChanged")
}

#if os(iOS)

/// Buttons on the workout's Lock Screen card. They run in the app's process, in the background, so they only
/// touch the App Group; the app moves logged sets into the workout (`GymSync.merge`).
enum GymLiveActions {
    static func changed() async {
        await MainActor.run { NotificationCenter.default.post(name: .gymLiveChanged, object: nil) }
        await NowActivity.sync()
        WidgetCenter.shared.reloadTimelines(ofKind: "Now")
    }
}

/// − and + around the reps.
struct GymRepsIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Change reps"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Change")
    var delta: Int

    init() {}

    init(delta: Int) {
        self.delta = delta
    }

    func perform() async throws -> some IntentResult {
        if var live = SharedStore.activeGym {
            live.adjust(by: delta, at: Date())
            SharedStore.activeGym = live
        }
        await GymLiveActions.changed()
        return .result()
    }
}

/// Logs the set on the card and starts the rest.
struct GymLogIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log set"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Set")
    var setID: String

    init() {}

    init(setID: String) {
        self.setID = setID
    }

    func perform() async throws -> some IntentResult {
        let now = Date()
        if var live = SharedStore.activeGym, !live.isPaused, let logged = live.logCurrent(expecting: setID, at: now) {
            SharedStore.addPendingGymSet(logged)
            SharedStore.activeGym = live
            if live.current != nil {
                let rest = GymRest(start: now, end: now.addingTimeInterval(Double(max(live.restSeconds, 1))),
                                   next: live.nextLabel, workout: live.workout)
                SharedStore.activeRest = rest
                await RestNotice.schedule(rest, at: now)
            } else {
                SharedStore.activeRest = nil
                RestNotice.cancel()
            }
        }
        await GymLiveActions.changed()
        return .result()
    }
}

/// "+30s" while resting.
struct GymRestMoreIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Rest longer"
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let now = Date()
        if var rest = SharedStore.activeRest, rest.isRunning(at: now) {
            rest.setRemaining(rest.remaining(at: now) + 30, at: now)
            SharedStore.activeRest = rest
            await RestNotice.schedule(rest, at: now)
        }
        await GymLiveActions.changed()
        return .result()
    }
}

/// Resume on a paused workout's card.
struct GymResumeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Resume workout"
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let now = Date()
        if var live = SharedStore.activeGym, live.isPaused {
            live.resume(at: now)
            SharedStore.activeGym = live
            if var rest = SharedStore.activeRest, rest.isPaused {
                rest.resume(at: now)
                SharedStore.activeRest = rest
                await RestNotice.schedule(rest, at: now)
            }
        }
        await GymLiveActions.changed()
        return .result()
    }
}
#endif
