#if os(iOS)
import SwiftUI
import SwiftData

/// How to do a move.
struct OneFormPage: View {
    let exercise: String

    var body: some View {
        OnePage("OneFormPage") { OneNote("Coming soon") }
    }
}

#endif
