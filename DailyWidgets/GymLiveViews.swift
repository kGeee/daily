import WidgetKit
import SwiftUI
import AppIntents

/// The workout on the Lock Screen and in the Dynamic Island: the set you're on with − and + for the reps and
/// Log set, the rest counting down between sets, and what you did at the end.

extension GymCard {
    /// A finished rest looks like the next set: the card can't be redrawn by the app at that moment, so it
    /// already holds the set and flips by itself when it goes stale.
    func now(isStale: Bool) -> Phase { phase == .rest && isStale ? .lift : phase }

    func title(isStale: Bool) -> String {
        switch now(isStale: isStale) {
        case .lift: return exercise
        case .rest: return "Rest"
        case .paused: return "Paused"
        case .allDone: return "All sets done"
        case .finished: return workout + " done"
        }
    }

    func subtitle(isStale: Bool) -> String {
        switch now(isStale: isStale) {
        case .lift: return (phase == .rest ? "Rest is over. " : "") + setLabel
        case .rest: return "Next: \(exercise)" + (load.isEmpty ? "" : " at \(load)")
        case .paused: return exercise.isEmpty ? workout : "\(exercise), \(setLabel.lowercased())"
        case .allDone: return "Open Daily to finish"
        case .finished: return result
        }
    }
}

/// The weight, drawn small.
struct GymGear: View {
    let card: GymCard
    let size: CGFloat

    var body: some View {
        if ["barbell", "dumbbell", "kettlebell", "machine"].contains(card.gear) {
            let height = GearView.height(kind: card.gear, weight: card.weight, plates: card.plates)
            GearView(kind: card.gear, weight: card.weight, plates: card.plates, unit: unit(height),
                     colors: .init(steel: .white.opacity(0.45), dark: .white, mid: .white.opacity(0.75), label: .black))
                .frame(width: size, height: size)
                .clipped()
        } else {
            Image(systemName: card.phase == .finished ? "trophy.fill" : card.symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
        }
    }

    private func unit(_ height: CGFloat) -> CGFloat {
        let width: CGFloat
        switch card.gear {
        case "barbell": width = 390
        case "dumbbell": width = 320
        case "kettlebell": width = 180
        default: width = 190
        }
        return size / max(width, height)
    }
}

/// The number on the right: rest left, the weight, or what you moved.
struct GymFigure: View {
    let card: GymCard
    let state: NowAttributes.ContentState
    let isStale: Bool
    var isCompact = false

    var body: some View {
        switch card.now(isStale: isStale) {
        case .rest:
            Text(timerInterval: state.start...state.end, countsDown: true)
                .multilineTextAlignment(.trailing)
        case .lift:
            Text(isCompact ? card.shortLoad : (card.load.isEmpty ? card.repsLabel : card.load))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        case .paused:
            Text(Pomodoro.clock(state.pausedRemaining ?? card.elapsed ?? 0))
        case .allDone:
            Image(systemName: "checkmark")
        case .finished:
            Text(isCompact ? "Done" : card.moved)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

/// A mark for each set, grouped by exercise.
struct GymMarks: View {
    let marks: [GymCard.Mark]

    var body: some View {
        HStack(spacing: 7) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                HStack(spacing: 2) {
                    ForEach(0..<max(mark.total, 1), id: \.self) { i in
                        Capsule()
                            .fill(Color.white.opacity(i < mark.done ? 1 : 0.28))
                            .frame(height: 5)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(marks.reduce(0) { $0 + $1.done }) of \(marks.reduce(0) { $0 + $1.total }) sets done")
    }
}

struct GymPill<I: AppIntent>: View {
    let title: String
    var isMain = false
    let intent: I

    var body: some View {
        Button(intent: intent) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(isMain ? Color.widgetInk : Color.white)
                .padding(.horizontal, isMain ? 18 : 14)
                .frame(height: 38)
                .background(isMain ? Color.white : Color.white.opacity(0.2), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The row of buttons, shared by the Lock Screen and the expanded Dynamic Island.
struct GymControls: View {
    let card: GymCard
    let state: NowAttributes.ContentState
    let isStale: Bool

    var body: some View {
        switch card.now(isStale: isStale) {
        case .lift:
            VStack(spacing: 9) {
                HStack(spacing: 8) {
                    round("minus", label: "Fewer", delta: -1)
                    Text(card.repsLabel)
                        .font(.title3.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(minWidth: 74)
                    round("plus", label: "More", delta: 1)
                    Spacer(minLength: 4)
                    GymPill(title: "Log set", isMain: true, intent: GymLogIntent(setID: card.setID))
                }
                GymMarks(marks: card.marks)
            }
        case .rest:
            VStack(spacing: 10) {
                ProgressView(timerInterval: state.start...state.end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(.white)
                HStack(spacing: 8) {
                    GymMarks(marks: card.marks)
                    GymPill(title: "+30s", intent: GymRestMoreIntent())
                    GymPill(title: "I’m ready", isMain: true, intent: NowDoneIntent(itemID: NowActivity.restItemID))
                }
            }
        case .paused:
            HStack(spacing: 12) {
                GymMarks(marks: card.marks)
                GymPill(title: "Resume", isMain: true, intent: GymResumeIntent())
            }
        case .allDone:
            GymMarks(marks: card.marks)
        case .finished:
            HStack(spacing: 12) {
                GymMarks(marks: card.marks)
                // Moves the card on to what's happening now.
                if isStale { GymPill(title: "Update", intent: NowRefreshIntent()) }
            }
        }
    }

    private func round(_ symbol: String, label: String, delta: Int) -> some View {
        Button(intent: GymRepsIntent(delta: delta)) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Color.white.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label + (card.isTimed ? " seconds" : " reps"))
    }
}

struct GymLockScreenView: View {
    let card: GymCard
    let state: NowAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if card.now(isStale: isStale) == .rest {
            rest
        } else {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 12) {
                    GymGear(card: card, size: 42)
                        .padding(3)
                        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(card.title(isStale: isStale))
                            .font(.headline)
                            .lineLimit(1)
                        Text(card.subtitle(isStale: isStale))
                            .font(.footnote)
                            .opacity(0.9)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    GymFigure(card: card, state: state, isStale: isStale)
                        .font(.system(size: 28, weight: .bold).monospacedDigit())
                        .frame(maxWidth: 116, alignment: .trailing)
                }
                GymControls(card: card, state: state, isStale: isStale)
            }
            .foregroundStyle(.white)
        }
    }

    /// Between sets: the rest is the big number, and the next set is on the line above it.
    private var rest: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTop(symbol: "dumbbell.fill", title: card.exercise, detail: nextSet)
            HStack(alignment: .bottom, spacing: 8) {
                CardNumber(label: "Rest") { Text(timerInterval: state.start...state.end, countsDown: true) }
                CardPill(title: "+30s", isMain: false, intent: GymRestMoreIntent())
                CardPill(title: "I’m ready", intent: NowDoneIntent(itemID: NowActivity.restItemID))
            }
            ProgressView(timerInterval: state.start...state.end, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(.white)
            GymMarks(marks: card.marks)
        }
        .foregroundStyle(.white)
    }

    private var nextSet: String {
        card.load.isEmpty ? card.setLabel + " next" : card.setLabel + ", " + card.load
    }
}
