import Foundation
#if os(iOS)
import ActivityKit
#endif
import AppIntents
import WidgetKit

#if os(iOS)
/// The lock-screen / Dynamic Island countdown for your next departure (iPhone only).
struct DepartureAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var subtitle: String
        var departure: Date
        var leaveBy: Date
        var symbol: String
    }
}
#endif

/// "+8 oz" button on the water widget. Runs without opening the app.
struct AddWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Add water"
    static var description = IntentDescription("Log water in Daily.")

    @Parameter(title: "Ounces", default: 8)
    var ounces: Int

    init() {}

    init(ounces: Int) {
        self.ounces = ounces
    }

    func perform() async throws -> some IntentResult {
        SharedStore.addPendingWater(ounces)
        WidgetCenter.shared.reloadTimelines(ofKind: "Water")
        return .result()
    }
}

/// Check circle on the timeline widget.
struct ToggleBlockIntent: AppIntent {
    static var title: LocalizedStringResource = "Check off"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Item")
    var itemID: String

    init() {}

    init(itemID: String) {
        self.itemID = itemID
    }

    func perform() async throws -> some IntentResult {
        SharedStore.togglePendingCheck(itemID)
        WidgetCenter.shared.reloadTimelines(ofKind: "Timeline")
        return .result()
    }
}

/// "See the trip" on the Lock Screen: opens the app, where Today has your ride.
struct SeeTripIntent: AppIntent {
    static var title: LocalizedStringResource = "See the trip"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        TripRequest.ask()
        return .result()
    }
}

/// Remembers for a minute that the app was opened to see a trip, so it can go straight to it.
enum TripRequest {
    private static let key = "openTrip"
    /// Posted too, because the app can already be on screen by the time the button's action runs.
    static let asked = Notification.Name("daily.openTrip")

    static func ask(at date: Date = Date()) {
        SharedStore.defaults.set(date, forKey: key)
        NotificationCenter.default.post(name: asked, object: nil)
    }

    static func take(at date: Date = Date()) -> Bool {
        defer { SharedStore.defaults.removeObject(forKey: key) }
        guard let asked = SharedStore.defaults.object(forKey: key) as? Date else { return false }
        return abs(date.timeIntervalSince(asked)) < 60
    }
}

/// "+" on the timeline widget: opens the app straight to a new event.
struct AddEventIntent: AppIntent {
    static var title: LocalizedStringResource = "Add event"
    static var openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        SharedStore.requestAddEvent()
        return .result()
    }
}
