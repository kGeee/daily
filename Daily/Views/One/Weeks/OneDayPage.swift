#if os(iOS)
import SwiftUI
import SwiftData

/// Any one day: what's planned if it's ahead, how it went if it's past.
struct OneDayPage: View {
    let day: Date

    var body: some View {
        OnePage("OneDayPage") { OneNote("Coming soon") }
    }
}

#endif
