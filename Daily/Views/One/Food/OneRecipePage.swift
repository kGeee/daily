#if os(iOS)
import SwiftUI
import SwiftData

/// One recipe: what you need, the steps, start cooking.
struct OneRecipePage: View {
    let recipe: Recipe

    var body: some View {
        OnePage("OneRecipePage") { OneNote("Coming soon") }
    }
}

#endif
