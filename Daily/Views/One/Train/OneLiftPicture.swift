#if os(iOS)
import SwiftUI
import SwiftData

/// The moving figure for a lift, light on a page filled with color. Falls back to the still drawing.
struct OneLiftPicture: View {
    let exercise: String?
    /// The workout's name, for the fallback drawing.
    var workout: String = ""
    var onFill = true

    private var move: MoveFigure? { exercise.flatMap { MoveLibrary.match($0) } }

    var body: some View {
        Group {
            if let move {
                MoveFigureView(move: move, inset: 0.04, onColor: onFill, hasFloor: false)
            } else if onFill {
                Image(SpotArt.lift(for: workout, firstExercise: exercise)).resizable().scaledToFit()
            } else {
                // The still drawings are light, so on paper the equipment stands in.
                Image(systemName: LoadKind.of(exercise ?? "").symbol)
                    .font(.daily(size: 72, weight: .semibold))
                    .foregroundStyle(Palette.gym)
            }
        }
        .accessibilityHidden(true)
    }
}

#endif
