import SwiftUI

extension ScoreRing {
    var color: Color {
        switch self {
        case .body: return Palette.gym
        case .fuel: return Palette.food
        case .plan: return Palette.commute
        }
    }
}

/// Stroke width and the open space inside the score ring at a given size.
struct RingMetrics: Equatable {
    var stroke: CGFloat
    /// Width of the open space inside the ring.
    var inner: CGFloat

    init(size: CGFloat) {
        stroke = max(3, size / 10)
        inner = max(0, size - 2 * stroke)
    }
}

/// One ring split into three arcs (Body, Fuel, Plan), each as long as its share of today's points
/// and filled by the points earned. Deliberately not nested rings, so it doesn't look like Apple's Activity rings.
struct ScoreRings<Center: View>: View {
    let score: DayScore
    var size: CGFloat = 122
    @ViewBuilder var center: () -> Center

    struct Segment: Identifiable {
        var ring: ScoreRing
        var start: Double
        var end: Double
        var filled: Double
        var id: ScoreRing { ring }
    }

    /// Each part's arc and how much of it is filled, as fractions of the circle.
    private var segments: [Segment] {
        let parts = ScoreRing.allCases.filter { !score.items(in: $0).isEmpty }
        let total = Double(max(score.total, 1))
        let gap = parts.count > 1 ? 0.012 : 0
        var cursor = 0.0
        return parts.map { ring in
            let share = Double(score.items(in: ring).count) / total
            let start = cursor + gap / 2
            let end = cursor + share - gap / 2
            let filled = start + (end - start) * score.value(ring)
            cursor += share
            return Segment(ring: ring, start: start, end: max(start, end), filled: filled)
        }
    }

    var body: some View {
        let m = RingMetrics(size: size)
        ZStack {
            ZStack {
                ForEach(segments) { seg in
                    Circle()
                        .trim(from: seg.start, to: seg.end)
                        .stroke(seg.ring.color.opacity(0.18), style: StrokeStyle(lineWidth: m.stroke, lineCap: .butt))
                    Circle()
                        .trim(from: seg.start, to: seg.filled)
                        .stroke(seg.ring.color, style: StrokeStyle(lineWidth: m.stroke, lineCap: .butt))
                        .animation(.snappy(duration: 0.6), value: seg.filled)
                }
            }
            .rotationEffect(.degrees(-90))
            .padding(m.stroke / 2)
            center()
                .frame(maxWidth: m.inner * 0.82, maxHeight: m.inner * 0.82)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ScoreRings.spoken(score))
    }

    /// "Day score 4 of 10: Body 0 of 2, Fuel 1 of 3, Plan 3 of 5"
    static func spoken(_ score: DayScore) -> String {
        let parts = ScoreRing.allCases.filter { !score.items(in: $0).isEmpty }
            .map { "\($0.title) \(score.points(in: $0)) of \(score.items(in: $0).count)" }
        return "Day score \(score.points) of \(score.total): " + parts.joined(separator: ", ")
    }
}

extension ScoreRings where Center == EmptyView {
    init(score: DayScore, size: CGFloat = 122) {
        self.init(score: score, size: size) { EmptyView() }
    }
}

/// Today's score card: the ring, the points in each part, a nudge, and any streaks that are going.
struct DayScoreCard: View {
    let score: DayScore
    let streaks: [ScoreBuilder.StreakSummary]
    var onOpenScore: () -> Void
    var onOpenStreaks: () -> Void

    init(score: DayScore, streaks: [ScoreBuilder.StreakSummary],
         onOpenScore: @escaping () -> Void, onOpenStreaks: @escaping () -> Void) {
        self.score = score
        self.streaks = streaks
        self.onOpenScore = onOpenScore
        self.onOpenStreaks = onOpenStreaks
    }

    /// Only streaks that are actually going (a row of zeros just reads as failure).
    private var going: [ScoreBuilder.StreakSummary] { streaks.filter { $0.current > 0 } }

    var body: some View {
        VStack(spacing: 10) {
            Button(action: onOpenScore) {
                HStack(spacing: 16) {
                    ScoreRings(score: score, size: 84) {
                        Text(score.label)
                            .font(.daily(size: 19, weight: .heavy).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .contentTransition(.numericText())
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(ScoreRing.allCases.filter { !score.items(in: $0).isEmpty }) { ring in
                            ringRow(ring)
                        }
                        if let hint = score.hint {
                            Text(hint)
                                .font(.daily(.caption).weight(.semibold))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        } else {
                            Label("Every point today", systemImage: "checkmark.seal.fill")
                                .font(.daily(.caption).weight(.bold))
                                .foregroundStyle(Palette.foodText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .card()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ScoreRings<EmptyView>.spoken(score))
            .accessibilityHint("Shows what earns each point")

            if !going.isEmpty {
                Button(action: onOpenStreaks) {
                    HStack(spacing: 8) {
                        ForEach(going.prefix(3)) { s in
                            Label("\(s.current) " + shortLabel(s), systemImage: s.symbol)
                                .font(.daily(.footnote).weight(.bold))
                                .foregroundStyle(Palette.gymText)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .background(Palette.gymTint, in: Capsule())
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Streaks")
            }
        }
    }

    private func shortLabel(_ s: ScoreBuilder.StreakSummary) -> String {
        let one = s.current == 1
        switch s.id {
        case "log": return one ? "day logging" : "days logging"
        case "home": return one ? "home-meal day" : "home-meal days"
        case "closed": return one ? "perfect day" : "perfect days"
        case "checkin": return one ? "check-in" : "check-ins"
        case "gym": return one ? "gym week" : "gym weeks"
        default: return s.unit
        }
    }

    private func ringRow(_ ring: ScoreRing) -> some View {
        HStack(spacing: 8) {
            Circle().fill(ring.color).frame(width: 8, height: 8)
            Text(ring.title)
                .font(.daily(.subheadline).weight(.semibold))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 4)
            Text("\(score.points(in: ring))/\(score.items(in: ring).count)")
                .font(.daily(.subheadline).weight(.heavy).monospacedDigit())
                .foregroundStyle(Palette.ink)
        }
    }
}

/// What earns each point today.
struct ScoreDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let score: DayScore
    let bestThisWeek: (day: Date, score: Int)?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ScoreRings(score: score, size: 170) {
                    VStack(spacing: 0) {
                        Text(score.label)
                            .font(.daily(size: 34, weight: .heavy).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("POINTS")
                            .font(.daily(.caption2).weight(.bold))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .padding(.top, 24)
                if let best = bestThisWeek {
                    Text("Best this week: \(best.score)% on \(best.day.formatted(.dateTime.weekday(.wide)))")
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                }
                ForEach(ScoreRing.allCases.filter { !score.items(in: $0).isEmpty }) { ring in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Circle().fill(ring.color).frame(width: 10, height: 10)
                            Text(ring.title).font(.daily(.headline)).foregroundStyle(Palette.ink)
                            Spacer()
                            Text("\(score.points(in: ring))/\(score.items(in: ring).count)")
                                .font(.daily(.subheadline).weight(.heavy).monospacedDigit())
                                .foregroundStyle(ring.color)
                        }
                        ForEach(score.items(in: ring)) { item in
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .strokeBorder(item.isDone ? Color.clear : Palette.idle, lineWidth: 2)
                                        .background(Circle().fill(item.isDone ? ring.color : Color.clear))
                                    if item.isDone {
                                        Image(systemName: "checkmark")
                                            .font(.daily(size: 11, weight: .heavy))
                                            .foregroundStyle(Palette.onAccent)
                                    }
                                }
                                .frame(width: 22, height: 22)
                                Text(item.title)
                                    .font(.daily(.subheadline))
                                    .foregroundStyle(item.isDone ? Palette.ink : Palette.muted)
                                Spacer()
                                if !item.isDone && item.progress > 0 {
                                    Text("\(Int((item.progress * 100).rounded()))%")
                                        .font(.daily(.caption).weight(.bold))
                                        .foregroundStyle(Palette.faint)
                                }
                            }
                            .padding(.vertical, 5)
                        }
                    }
                    .card()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }
}
