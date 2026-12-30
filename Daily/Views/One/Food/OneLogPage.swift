#if os(iOS)
import SwiftUI
import SwiftData

/// Log something you didn't plan.
struct OneLogPage: View {
    /// The meal it counts as. Nil guesses from the time.
    var slot: MealSlot? = nil

    var body: some View {
        OnePage("OneLogPage") { OneNote("Coming soon") }
    }
}

#endif
