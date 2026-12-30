#if os(iOS)
import SwiftUI
import SwiftData

/// The month: photos, food and what you trained.
struct OneMonthPage: View {
    @Binding var zoom: OneZoom

    var body: some View {
        OnePage("OneMonthPage") { OneNote("Coming soon") }
    }
}

#endif
