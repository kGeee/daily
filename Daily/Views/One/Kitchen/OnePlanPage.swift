#if os(iOS)
import SwiftUI
import SwiftData

/// Plan the week: dinners, prep, groceries.
struct OnePlanPage: View {
    /// 0 is this week, 1 is next week.
    var weeksAhead = 1

    var body: some View {
        OnePage("OnePlanPage") { OneNote("Coming soon") }
    }
}

#endif
