import SwiftUI
import SwiftData
import Charts

/// Wraps an exercise name so it can drive `.sheet(item:)`.
struct LiftRef: Identifiable, Hashable {
    let name: String
    var id: String { name }
}

// MARK: - One exercise's history

struct ExerciseHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var allSets: [SetLog]
    let exercise: String
    var showsDone = true

    enum Metric: String, CaseIterable { case oneRM, top, volume, reps }
    @State private var metric: Metric = .oneRM
    @State private var showForm = false

    var body: some View {
        let points = LiftProgress.points(for: exercise, in: LiftProgress.sets(from: allSets))
        let bodyweight = LiftProgress.isBodyweight(points)
        let records = LiftProgress.records(points)
        let metrics: [Metric] = bodyweight ? [.reps] : [.oneRM, .top, .volume]
        let shown = metrics.contains(metric) ? metric : metrics[0]

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionLabel(text: "\(points.count) workout\(points.count == 1 ? "" : "s") · \(LoadKind.of(exercise).title)")
                        Text(exercise)
                            .font(.daily(size: 28, weight: .heavy))
                            .foregroundStyle(Palette.ink)
                    }
                    Spacer()
                    if showsDone {
                        Button("Done") { dismiss() }
                            .font(.daily(.headline))
                            .foregroundStyle(Palette.gymText)
                    }
                }
                .padding(.top, 12)

                if points.isEmpty {
                    Text("Finish a set of \(exercise) and its history shows up here.")
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                        .card()
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        if metrics.count > 1 {
                            PillSegment(metrics, selection: Binding(get: { shown }, set: { metric = $0 })) { m in
                                switch m {
                                case .oneRM: return "Est. 1RM"
                                case .top: return "Top set"
                                case .volume: return "Volume"
                                case .reps: return "Reps"
                                }
                            }
                        }
                        chart(points, metric: shown)
                            .frame(height: 190)
                        Text(caption(shown))
                            .font(.daily(.caption))
                            .foregroundStyle(Palette.muted)
                    }
                    .card()

                    recordsGrid(records, bodyweight: bodyweight)

                    VStack(alignment: .leading, spacing: 0) {
                        SectionLabel(text: "Workouts").padding(.bottom, 6)
                        ForEach(points.reversed()) { p in
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.date.formatted(.dateTime.month(.abbreviated).day()))
                                    .font(.daily(.subheadline).weight(.bold))
                                    .foregroundStyle(Palette.ink)
                                    .frame(width: 64, alignment: .leading)
                                Text(LiftProgress.describe(p.sets))
                                    .font(.daily(.subheadline))
                                    .foregroundStyle(Palette.muted)
                                Spacer(minLength: 6)
                                if !bodyweight {
                                    Text(Coach.format(p.best1RM.rounded()))
                                        .font(.daily(.caption).weight(.bold))
                                        .foregroundStyle(Palette.gymText)
                                }
                            }
                            .padding(.vertical, 8)
                            if p.id != points.first?.id { Divider().overlay(Palette.line) }
                        }
                    }
                    .card()
                }

                if let move = FormMove.match(exercise) {
                    Button { showForm = true } label: {
                        Label("How to do a \(move.title.lowercased())", systemImage: "figure.strengthtraining.traditional")
                            .font(.daily(.subheadline).weight(.bold))
                            .foregroundStyle(Palette.gymText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Palette.gymTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showForm) { FormGuideSheet(move: move, exerciseName: exercise) }
                }
            }
            .padding(16)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private func value(_ p: LiftPoint, _ metric: Metric) -> Double {
        switch metric {
        case .oneRM: return p.best1RM
        case .top: return p.topWeight
        case .volume: return p.volume
        case .reps: return Double(p.maxReps)
        }
    }

    private func caption(_ metric: Metric) -> String {
        switch metric {
        case .oneRM: return "Estimated one-rep max from your best set each workout (weight × (1 + reps ÷ 30))."
        case .top: return "Heaviest weight you finished a set with each workout."
        case .volume: return "Weight × reps over all working sets (warm-ups left out)."
        case .reps: return "Most reps in one set each workout."
        }
    }

    private func chart(_ points: [LiftPoint], metric: Metric) -> some View {
        let values = points.map { value($0, metric) }
        let low = (values.min() ?? 0), high = (values.max() ?? 1)
        let pad = max((high - low) * 0.15, 1)
        return Chart(points) { p in
            LineMark(x: .value("Date", p.date), y: .value("Value", value(p, metric)))
                .foregroundStyle(Palette.gym)
                .interpolationMethod(.monotone)
            PointMark(x: .value("Date", p.date), y: .value("Value", value(p, metric)))
                .foregroundStyle(Palette.gym)
                .symbolSize(points.count > 20 ? 18 : 40)
        }
        .chartYScale(domain: max(low - pad, 0)...(high + pad))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Palette.line)
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.daily(.caption2))
                    .foregroundStyle(Palette.muted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Palette.line)
                AxisValueLabel()
                    .font(.daily(.caption2))
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    private func recordsGrid(_ r: LiftRecords, bodyweight: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            if !bodyweight {
                if let h = r.heaviest { recordTile("Heaviest", "\(Coach.format(h.weight)) × \(h.reps)", h.date) }
                if let e = r.best1RM { recordTile("Best est. 1RM", "\(Coach.format(e.value.rounded())) lb", e.date) }
            }
            if let m = r.mostReps {
                recordTile("Most reps", bodyweight || m.weight <= 0 ? "\(m.reps)" : "\(m.reps) @ \(Coach.format(m.weight))", m.date)
            }
            if !bodyweight, let v = r.bestVolume { recordTile("Best volume", "\(Int(v.value).formatted()) lb", v.date) }
        }
    }

    private func recordTile(_ label: String, _ value: String, _ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "trophy.fill").font(.daily(.caption)).foregroundStyle(Palette.gym)
                Text(label.uppercased()).font(.daily(.caption2).weight(.heavy)).foregroundStyle(Palette.muted)
            }
            Text(value)
                .font(.daily(size: 20, weight: .heavy))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
                .font(.daily(.caption2))
                .foregroundStyle(Palette.faint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Your lifts (Gym home)

struct LiftsCard: View {
    let summaries: [LiftSummary]
    var onOpen: (String) -> Void
    var onSeeAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SectionLabel(text: "Your lifts")
                Spacer()
                if summaries.count > 5 {
                    Button("See all", action: onSeeAll)
                        .font(.daily(.footnote).weight(.bold))
                        .foregroundStyle(Palette.gymText)
                }
            }
            .padding(.bottom, 6)
            ForEach(summaries.prefix(5)) { s in
                LiftSummaryRow(summary: s) { onOpen(s.exercise) }
                if s.id != summaries.prefix(5).last?.id { Divider().overlay(Palette.line) }
            }
        }
        .card()
    }
}

struct LiftSummaryRow: View {
    let summary: LiftSummary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.exercise)
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.ink)
                    Text(summary.lastDate.formatted(.dateTime.month(.abbreviated).day()) + " · " + LiftProgress.describe(summary.latest.sets))
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(summary.isBodyweight ? "\(summary.latest.maxReps) reps" : "\(Coach.format(summary.latest.best1RM.rounded())) lb")
                        .font(.daily(.subheadline).weight(.heavy))
                        .foregroundStyle(Palette.ink)
                    if let change = summary.change, abs(change) >= 0.5 {
                        Text((change > 0 ? "▲ " : "▼ ") + Coach.format(abs(change).rounded()))
                            .font(.daily(.caption2).weight(.bold))
                            .foregroundStyle(change > 0 ? Palette.gymText : Palette.muted)
                    } else {
                        Text(summary.isBodyweight ? "best set" : "est. 1RM")
                            .font(.daily(.caption2))
                            .foregroundStyle(Palette.faint)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Every exercise you've logged.
struct AllLiftsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let summaries: [LiftSummary]
    @State private var query = ""
    @State private var open: LiftRef?

    var body: some View {
        let shown = query.isEmpty ? summaries : summaries.filter { $0.exercise.localizedCaseInsensitiveContains(query) }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Your lifts")
                        .font(.daily(size: 28, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.gymText)
                }
                .padding(.top, 12)
                TextField("Search exercises", text: $query)
                    .font(.daily(.body))
                    .padding(12)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(spacing: 0) {
                    ForEach(shown) { s in
                        LiftSummaryRow(summary: s) { open = LiftRef(name: s.exercise) }
                        if s.id != shown.last?.id { Divider().overlay(Palette.line) }
                    }
                }
                .card()
            }
            .padding(16)
        }
        .background(Palette.bg.ignoresSafeArea())
        .sheet(item: $open) { ref in ExerciseHistoryView(exercise: ref.name) }
    }
}

// MARK: - Add or swap an exercise

struct ExercisePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var allSets: [SetLog]
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    let title: String
    let exclude: [String]
    var onPick: (String) -> Void

    @State private var query = ""

    var body: some View {
        let typed = query.trimmingCharacters(in: .whitespaces)
        let options = WorkoutFlow.suggestions(query: typed, yours: WorkoutFlow.yours(allSets, templates: templates), exclude: exclude, limit: 90)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(title)
                        .font(.daily(size: 26, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.muted)
                }
                .padding(.top, 12)
                TextField("Search or type a new exercise", text: $query)
                    .font(.daily(.body))
                    .padding(12)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onSubmit { if !typed.isEmpty { pick(typed) } }

                LazyVStack(spacing: 0) {
                    if !typed.isEmpty && !options.contains(where: { $0.caseInsensitiveCompare(typed) == .orderedSame })
                        && !exclude.contains(where: { $0.caseInsensitiveCompare(typed) == .orderedSame }) {
                        row("Add “\(typed)”", symbol: "plus.circle.fill") { pick(typed) }
                        Divider().overlay(Palette.line)
                    }
                    ForEach(options, id: \.self) { name in
                        exerciseRow(name)
                        if name != options.last { Divider().overlay(Palette.line) }
                    }
                }
                .card(padding: 8)
            }
            .padding(16)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private func row(_ text: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(Palette.gym)
                    .frame(width: 24)
                Text(text)
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func exerciseRow(_ name: String) -> some View {
        Button { pick(name) } label: {
            HStack(spacing: 12) {
                MoveTile(exercise: name, size: 48, isMoving: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                    Text(LoadKind.of(name).title)
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.muted)
                }
                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ name: String) {
        onPick(name)
        dismiss()
    }
}
