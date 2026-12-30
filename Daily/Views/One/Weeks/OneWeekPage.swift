#if os(iOS)
import SwiftUI
import SwiftData

/// The week, a line a day.
struct OneWeekPage: View {
    @Binding var zoom: OneZoom

    var body: some View {
        OnePage("OneWeekPage") { OneNote("Coming soon") }
    }
}

#endif
