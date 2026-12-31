#if os(iOS)
import SwiftUI

/// Today's meals and training as dots with their times: done ones are checked, the next one is outlined.
/// Food and Train both start with it.
struct OneDayStrip: View {
    let data: OneData

    var body: some View {
        let items = data.items(on: data.now).filter { $0.kind == .meal || $0.kind == .workout }
        let nextID = OneFood.next(items, at: data.now, workouts: true)?.id
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                dot(item, isNext: item.id == nextID, isFirst: index == 0, isLast: index == items.count - 1)
            }
        }
        .padding(.vertical, 4)
    }

    private func dot(_ item: OneThing.Item, isNext: Bool, isFirst: Bool, isLast: Bool) -> some View {
        VStack(spacing: 5) {
            ZStack {
                HStack(spacing: 0) {
                    Rectangle().fill(isFirst ? Color.clear : Palette.idle).frame(height: 3)
                    Rectangle().fill(isLast ? Color.clear : Palette.idle).frame(height: 3)
                }
                badge(item, isNext: isNext)
            }
            Text(OneFood.time(item.start))
                .font(.daily(size: 13, weight: .bold))
                .foregroundStyle(isNext ? Palette.ink : Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(item, isNext: isNext))
    }

    private func badge(_ item: OneThing.Item, isNext: Bool) -> some View {
        let training = item.kind == .workout
        let shape = RoundedRectangle(cornerRadius: training ? 13 : 19, style: training ? .continuous : .circular)
        let main = training ? Palette.gym : Palette.food
        let tint = training ? Palette.gymTint : Palette.foodTint
        let quiet = training ? Palette.gymText : Palette.foodText
        return Image(systemName: item.done ? "checkmark" : (training ? "dumbbell" : "fork.knife"))
            .font(.daily(size: 15, weight: .bold))
            .foregroundStyle(item.done ? Palette.onAccent : quiet)
            .frame(width: 38, height: 38)
            .background(item.done ? main : tint, in: shape)
            .overlay { shape.strokeBorder(main, lineWidth: 2) }
            .padding(4)
            .background(Palette.bg, in: RoundedRectangle(cornerRadius: training ? 17 : 23, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: training ? 17 : 23, style: .continuous)
                    .strokeBorder(isNext ? Palette.ink : Color.clear, lineWidth: 3)
            }
    }

    private func label(_ item: OneThing.Item, isNext: Bool) -> String {
        var text = item.title + " at " + OneFood.time(item.start)
        if item.done { text += ", done" }
        if isNext { text += ", next" }
        return text
    }
}
#endif
