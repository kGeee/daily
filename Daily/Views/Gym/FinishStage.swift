import SwiftUI

/// After the last set: every set you did drops onto the stack, and sliding finishes the workout.
struct FinishStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let session: WorkoutSession
    let done: [SetLog]
    /// "8 reps logged", for Undo.
    let undoLabel: String?
    var onUndo: () -> Void
    var onOpenList: () -> Void
    var onFinish: () -> Void
    /// Shows the rest of the app while the workout stays open.
    var onLeave: (() -> Void)?

    @State private var dropped = 0

    private var exercises: [String] { session.exercises }

    var body: some View {
        let totals = WorkoutTotals(done)
        GeometryReader { geo in
            VStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text(done.isEmpty ? "Nothing logged yet" : "You moved")
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.muted)
                    Text(shownTotal(totals))
                        .font(.daily(size: min(72, geo.size.height * 0.11), weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(totals.isWeight ? "pounds" : "reps")
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.muted)
                }
                .padding(.top, 16)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topLeading) {
                    if let onLeave { LeaveWorkoutButton(action: onLeave) }
                }

                tower
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                HStack(spacing: 8) {
                    stat("\(session.activeMinutes) min", "in the gym")
                    stat("\(Burn.estimate(for: session)) cal", "burned")
                    stat("\(done.count)", done.count == 1 ? "set" : "sets")
                }
                HStack(spacing: 8) {
                    if let undoLabel {
                        smallButton(undoLabel + ". Undo", action: onUndo)
                    }
                    smallButton("Add exercise or cardio", action: onOpenList)
                }
                SlideToFinish(action: onFinish)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .background { Palette.bg.ignoresSafeArea() }
        .sensoryFeedback(.impact(weight: .medium), trigger: dropped)
        .task {
            guard !reduceMotion else {
                dropped = done.count
                return
            }
            for i in 0..<done.count {
                try? await Task.sleep(for: .seconds(i == 0 ? 0.35 : 0.13))
                withAnimation(.bouncy(duration: 0.4)) { dropped = i + 1 }
            }
        }
    }

    private func shownTotal(_ totals: WorkoutTotals) -> String {
        let part = WorkoutTotals(Array(done.prefix(dropped)))
        return totals.isWeight ? Int(part.pounds).formatted() : part.reps.formatted()
    }

    private var tower: some View {
        let most = done.map(size).max() ?? 1
        return GeometryReader { geo in
            let gap: CGFloat = 3
            let height = min(27, (geo.size.height - gap * CGFloat(done.count)) / CGFloat(max(done.count, 1)))
            VStack(spacing: gap) {
                Spacer(minLength: 0)
                ForEach(Array(done.enumerated().reversed()), id: \.offset) { index, set in
                    let width = 90 + min(geo.size.width - 110, 230) * CGFloat(size(set) / most)
                    Text(height >= 16 ? label(set) : "")
                        .font(.daily(size: min(14, height * 0.6), weight: .bold))
                        .foregroundStyle(Palette.heroOn)
                        .lineLimit(1)
                        .frame(width: width, height: max(height, 3))
                        .background(shade(set.exercise), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .opacity(index < dropped ? 1 : 0)
                        .offset(y: index < dropped ? 0 : -160)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func size(_ set: SetLog) -> Double { max(set.weight, 1) * Double(max(set.reps, 1)) }

    private func label(_ set: SetLog) -> String {
        set.weight > 0 ? "\(Coach.format(set.weight)) × \(set.reps)" : GymUnits.count(set.reps, set.exercise)
    }

    /// Exercises take turns in two shades so they can be told apart.
    private func shade(_ exercise: String) -> Color {
        (exercises.firstIndex(of: exercise) ?? 0) % 2 == 0 ? Palette.spotGym : Palette.figureFar
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.daily(size: 20, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label).font(.daily(size: 14)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(SpotPillStyle(fill: Palette.card, ink: Palette.ink))
    }
}

/// Finishing takes a slide, so a stray tap can't end the workout.
struct SlideToFinish: View {
    var title = "Slide to finish"
    var action: () -> Void
    @State private var offset: CGFloat = 0
    @State private var isDone = false

    var body: some View {
        GeometryReader { geo in
            let room = max(geo.size.width - 64, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.gymTint)
                Capsule()
                    .fill(Palette.spotGym)
                    .frame(width: 64 + offset)
                Text(isDone ? "Saved" : title)
                    .font(.daily(.headline))
                    .foregroundStyle(offset > room * 0.45 ? Palette.heroOn : Palette.gymText)
                    .frame(maxWidth: .infinity)
                Image(systemName: isDone ? "checkmark" : "chevron.right.2")
                    .font(.daily(size: 18, weight: .bold))
                    .foregroundStyle(Palette.spotGym)
                    .frame(width: 54, height: 54)
                    .background(Palette.heroOn, in: Circle())
                    .padding(.leading, 5)
                    .offset(x: offset)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        guard !isDone else { return }
                        offset = min(max(value.translation.width, 0), room)
                    }
                    .onEnded { _ in
                        if offset > room * 0.75 { complete(room) } else { withAnimation(.snappy) { offset = 0 } }
                    }
            )
        }
        .frame(height: 64)
        .sensoryFeedback(.success, trigger: isDone)
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Finish workout")
        .accessibilityAction { complete(0) }
    }

    private func complete(_ room: CGFloat) {
        guard !isDone else { return }
        isDone = true
        withAnimation(.snappy(duration: 0.2)) { offset = room }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.35))
            action()
        }
    }
}
