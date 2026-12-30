#if os(iOS)
import SwiftUI
import SwiftData

/// Your places and your scores; picking one logs the meal.
struct OneEatingOutPage: View {
    var slot: MealSlot? = nil

    var body: some View {
        OnePage("OneEatingOutPage") { OneNote("Coming soon") }
    }
}

#endif
