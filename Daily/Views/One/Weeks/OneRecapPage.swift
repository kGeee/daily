#if os(iOS)
import SwiftUI
import SwiftData

/// A month in numbers.
struct OneRecapPage: View {
    /// Any day in the month.
    let month: Date

    var body: some View {
        OnePage("OneRecapPage") { OneNote("Coming soon") }
    }
}

#endif
