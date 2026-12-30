import SwiftUI
import SwiftData
import Charts

/// Everything about one exercise in the workout you're in: how it's going, how to do it, and what you can
/// change. Replaces the "…" menus.
@MainActor
struct ExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var allSets: [SetLog]
    let runner: WorkoutRunner
    let exercise: String
    /// Opens the picker to swap it for another exercise.
    var onSwap: () -> Void

    enum Metric: String, CaseIterable {
        case max, top, volume, reps

        var title: String {
            switch self {
            case .max: return "Est. max"
            case .top: return "Top set"
            case .volume: return "Volume"
            case .reps: return "Reps"
            }
        }
    }

    @State private var metric: Metric = .max
    /// The workout under your finger on the chart.
    @State private var chosen: Date?
    @State private var kind: LoadKind
    @State private var showHistory = false
    @State private var showGuide = false
    @State private var confirmRemove = false
    @State private var warmupsAdded = false

    init(runner: WorkoutRunner, exercise: String, onSwap: @escaping () -> Void) {
        self.runner = runner
        self.exercise = exercise
        self.onSwap = onSwap
        _kind = State(initialValue: LoadKind.of(exercise))
    }

    private var isFirst: Bool { runner.session.exercises.first == exercise }
    private var isLast: Bool { runner.session.exercises.last == exercise }

    var body: some View {
        let points = LiftProgress.points(for: exercise, in: LiftProgress.sets(from: allSets))
        let last = GymHistory.lastSets(for: exercise, excluding: runner.session.persistentModelID, in: allSets)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    Text(exercise)
                        .font(.daily(size: 28, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.gymText)
                        .frame(minHeight: 44)
                }
                .padding(.top, 12)

                progress(points)
                actionsGrid
                coach(last)
                howTo
                equipment
            }
            .padding(16)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: chosen)
        .sensoryFeedback(.success, trigger: warmupsAdded)
        .sheet(isPresented: $showHistory) { ExerciseHistoryView(exercise: exercise) }
        .sheet(isPresented: $showGuide) {
            if let move = FormMove.match(exercise) { FormGuideSheet(move: move, exerciseName: exercise) }
        }
        .confirmationDialog("Take \(exercise) out of this workout?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                dismiss()
                runner.remove(exercise)
            }
        }
    }

    // MARK: Progress

    @ViewBuilder
    private func progress(_ points: [LiftPoint]) -> some View {
        if points.isEmpty {
            Text("Your progress shows up here after the first set.")
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
                .card()
        } else {
            let bodyweight = LiftProgress.isBodyweight(points)
            let metrics: [Metric] = bodyweight ? [.reps] : [.max, .top, .volume]
            let shown = metrics.contains(metric) ? metric : metrics[0]
            let recent = Array(points.suffix(12))
            let point = recent.first { $0.date == chosen } ?? recent[recent.count - 1]
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Int(value(point, shown).rounded()).formatted())
                        .font(.daily(size: 44, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.numericText())
                    Text(unit(shown))
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.muted)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(point.date.formatted(.dateTime.month(.abbreviated).day()) + ": " + LiftProgress.describe(point.sets))
                            .font(.daily(.subheadline).weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                        Text(LiftTrend.make(points).text)
                            .font(.daily(.caption).weight(.bold))
                            .foregroundStyle(Palette.gymText)
                    }
                }
                chart(recent, metric: shown, point: point)
                    .frame(height: 150)
                if metrics.count > 1 {
                    PillSegment(metrics, selection: Binding(get: { shown }, set: { metric = $0 })) { $0.title }
                }
                Button { showHistory = true } label: {
                    HStack {
                        Text("Records and every workout")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.gymText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .card()
        }
    }

    private func value(_ p: LiftPoint, _ metric: Metric) -> Double {
        switch metric {
        case .max: return p.best1RM
        case .top: return p.topWeight
        case .volume: return p.volume
        case .reps: return Double(p.maxReps)
        }
    }

    private func unit(_ metric: Metric) -> String {
        switch metric {
        case .max: return "lb, one-rep max"
        case .top: return "lb"
        case .volume: return "lb in all"
        case .reps: return GymUnits.isTimed(exercise) ? "sec" : "reps in a set"
        }
    }

    private func chart(_ points: [LiftPoint], metric: Metric, point: LiftPoint) -> some View {
        let values = points.map { value($0, metric) }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.2, 1)
        return Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Date", p.date), yStart: .value("Low", max(low - pad, 0)), yEnd: .value("Value", value(p, metric)))
                    .foregroundStyle(Palette.gym.opacity(0.13))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Date", p.date), y: .value("Value", value(p, metric)))
                    .foregroundStyle(Palette.gym)
                    .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            RuleMark(x: .value("Date", point.date))
                .foregroundStyle(Palette.idle)
            PointMark(x: .value("Date", point.date), y: .value("Value", value(point, metric)))
                .foregroundStyle(Palette.gym)
                .symbolSize(170)
        }
        .chartYScale(domain: max(low - pad, 0)...(high + pad))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.daily(.caption2))
                    .foregroundStyle(Palette.muted)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    // Alongside scrolling, so the page still moves when you start on the chart.
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in pick(at: drag.location, proxy: proxy, geo: geo, points: points) }
                    )
            }
        }
        .accessibilityLabel("Progress over \(points.count) workouts")
    }

    private func pick(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy, points: [LiftPoint]) {
        guard let frame = proxy.plotFrame else { return }
        let x = location.x - geo[frame].origin.x
        guard let date: Date = proxy.value(atX: x) else { return }
        let nearest = points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        if chosen != nearest?.date { chosen = nearest?.date }
    }

    // MARK: Changing it

    private var actionsGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            tile("Swap", "arrow.left.arrow.right") {
                dismiss()
                onSwap()
            }
            if kind != .bodyweight {
                tile(warmupsAdded ? "Added" : "Warm-ups", warmupsAdded ? "checkmark" : "flame.fill") {
                    runner.addWarmups(to: exercise)
                    warmupsAdded = true
                }
            }
            tile("Add set", "plus") { runner.addSet(to: exercise) }
            tile("Earlier", "arrow.up", isOff: isFirst) { runner.move(exercise, by: -1) }
            tile("Later", "arrow.down", isOff: isLast) { runner.move(exercise, by: 1) }
            tile("Remove", "trash.fill") { confirmRemove = true }
        }
    }

    private func tile(_ title: String, _ symbol: String, isOff: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.daily(size: 19, weight: .bold))
                    .foregroundStyle(Palette.gym)
                    .frame(height: 22)
                Text(title)
                    .font(.daily(.footnote).weight(.bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isOff)
        .opacity(isOff ? 0.4 : 1)
    }

    @ViewBuilder
    private func coach(_ last: [SetLog]) -> some View {
        if let target = Coach.target(lastSets: last) {
            let pending = runner.sets(of: exercise).filter { !$0.isDone && !$0.isWarmup }
            let differs = pending.contains { $0.weight != target.weight || $0.reps != target.reps }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last time: " + LiftProgress.describe(LiftProgress.sets(from: last)))
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                    Text("Today: " + (target.weight > 0 ? "\(Coach.format(target.weight)) lb × \(target.reps)" : GymUnits.count(target.reps, exercise)))
                        .font(.daily(.headline).weight(.heavy))
                        .foregroundStyle(Palette.ink)
                    Text(target.reason)
                        .font(.daily(.subheadline).weight(.semibold))
                        .foregroundStyle(Palette.gymText)
                }
                Spacer(minLength: 4)
                if differs {
                    Button("Use it") { runner.apply(target, to: exercise) }
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.onAccent)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(Palette.gym, in: Capsule())
                        .buttonStyle(.plain)
                }
            }
            .card(fill: Palette.gymTint)
        }
    }

    // MARK: How to do it

    @ViewBuilder
    private var howTo: some View {
        let move = MoveLibrary.match(exercise)
        let guide = FormMove.match(exercise)
        if move != nil || guide != nil {
            VStack(alignment: .leading, spacing: 12) {
                if let move {
                    HStack(alignment: .top, spacing: 14) {
                        MoveFigureView(move: move)
                            .frame(width: 124, height: 136)
                            .background(Palette.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        VStack(alignment: .leading, spacing: 8) {
                            Text("How to do it")
                                .font(.daily(.headline).weight(.heavy))
                                .foregroundStyle(Palette.ink)
                            ForEach(move.cues, id: \.self) { cue in
                                Text(cue)
                                    .font(.daily(.subheadline))
                                    .foregroundStyle(Palette.ink)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if guide != nil {
                    Button { showGuide = true } label: {
                        Label("See it in 3D", systemImage: "rotate.3d")
                            .font(.daily(.subheadline).weight(.bold))
                            .foregroundStyle(Palette.gymText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Palette.gymTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .card()
        }
    }

    private var equipment: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Equipment")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LoadKind.allCases) { option in
                        ChoiceChip(title: option.title, isOn: option == kind, tint: Palette.gym) {
                            LoadKind.set(option, for: exercise)
                            kind = option
                            runner.push()
                        }
                    }
                }
            }
        }
        .card()
    }
}
