#if os(iOS)
import SwiftUI
import SwiftData

/// Groceries and Kitchen, with the switch between them.
struct OneGroceriesPage: View {
    enum Side: String, CaseIterable, Identifiable {
        case groceries, kitchen
        var id: String { rawValue }
    }
    var start: Side = .groceries

    var body: some View {
        OnePage("OneGroceriesPage") { OneNote("Coming soon") }
    }
}

#endif
