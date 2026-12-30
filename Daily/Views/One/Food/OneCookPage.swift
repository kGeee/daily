#if os(iOS)
import SwiftUI
import SwiftData

/// Cooking, one step at a time.
struct OneCookPage: View {
    let recipe: Recipe

    var body: some View {
        OnePage("OneCookPage") { OneNote("Coming soon") }
    }
}

#endif
