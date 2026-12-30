#if os(iOS)
import SwiftUI
import SwiftData

/// Every saved recipe, what you can make now first.
struct OneRecipesPage: View {
    var body: some View {
        OnePage("OneRecipesPage") { OneNote("Coming soon") }
    }
}

#endif
