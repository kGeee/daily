#if os(iOS)
import SwiftUI
import SwiftData

/// How to do a move.
struct OneFormPage: View {
    let exercise: String

    @State private var isSlow = true
    @State private var show3D = false

    private var move: MoveFigure? { MoveLibrary.match(exercise) }
    private var guide: FormMove? { FormMove.match(exercise) }
    /// The longer guide where there is one, else the figure's own two cues.
    private var steps: [String] { (guide?.cues ?? move?.cues ?? []).map { OneTrain.curly($0) } }

    var body: some View {
        OnePage("How to do it") {
            Text(exercise)
                .font(.daily(size: 28, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            picture
            if move != nil || guide != nil { buttons }
            if steps.isEmpty {
                OneNote("There’s no guide for this one yet. Start light, and ask someone at the gym to watch your first sets.")
            } else {
                list
            }
            if let timed = move?.timed { OneNote("Counted in seconds: " + timed + ".") }
            OneNote("Stop if something hurts.")
        }
        .sheet(isPresented: $show3D) {
            if let guide { FormGuideSheet(move: guide, exerciseName: exercise) }
        }
    }

    @ViewBuilder
    private var picture: some View {
        if let move {
            MoveFigureView(move: move, speed: isSlow ? 0.5 : 1, inset: 0.04, hasFloor: false)
                .frame(maxWidth: .infinity)
                .frame(height: 260)
        } else {
            OneLiftPicture(exercise: exercise, onFill: false)
                .frame(maxWidth: .infinity)
                .frame(height: 200)
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if move != nil { OneChip("Slow motion", isOn: isSlow) { isSlow.toggle() } }
            if guide != nil { OneChip("See it in 3D", symbol: "rotate.3d", isOn: false) { show3D = true } }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                OneDivider()
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    Text("\(index + 1)")
                        .font(.daily(size: 21, weight: .bold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 18, alignment: .leading)
                    Text(step)
                        .font(.daily(size: 17))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 13)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

#endif
