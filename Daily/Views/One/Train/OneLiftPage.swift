#if os(iOS)
import SwiftUI
import SwiftData

/// How one lift has gone, and why today's weight.
struct OneLiftPage: View {
    let exercise: String

    var body: some View {
        OnePage("OneLiftPage") { OneNote("Coming soon") }
    }
}

#endif
