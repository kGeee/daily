#if os(iOS)
import SwiftUI
import SwiftData

/// The moving figure for a lift, light on a page filled with color. Falls back to the still drawing.
struct OneLiftPicture: View {
    let exercise: String?
    /// The workout's name, for the fallback drawing.
    var workout: String = ""
    var onFill = true

    var body: some View {
        Image(SpotArt.lift(for: workout, firstExercise: exercise))
            .resizable().scaledToFit().accessibilityHidden(true)
    }
}

#endif
