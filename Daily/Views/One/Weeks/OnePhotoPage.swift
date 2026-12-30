#if os(iOS)
import SwiftUI
import SwiftData

/// Today's photo and a line.
struct OnePhotoPage: View {
    var body: some View {
        OnePage("OnePhotoPage") { OneNote("Coming soon") }
    }
}

#endif
