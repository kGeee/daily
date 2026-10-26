import SwiftUI
import SwiftData

struct CommuteView: View {
    @Environment(\.modelContext) private var context
    @Query private var overrides: [DayTypeOverride]
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage(Pref.revision) private var revision = 0
    @State private var showSettings = false
    @State private var editingRoutine: DayType?
    @State private var stepEdit: StepDayEdit?

    private var planner: DayPlanner { DayPlanner(pattern: pattern, overrides: overrides) }

    /// Route names on the day picker: "Gym" here is the trip to the gym, not the Train tab.
    static func routeLabel(_ short: String) -> String {
        short == "Gym" ? "To gym" : short
    }

    var body: some View {
        let _ = revision
        TimelineView(.everyMinute) { tl in
            let today = Calendar.current.startOfDay(for: tl.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(now: tl.date)
                    if let type = planner.type(for: today) {
                        PillSegment(DayType.allCases, selection: Binding(
                            get: { type },
                            set: { setType($0, on: today) }
                        )) { CommuteView.routeLabel($0.short) }
                    }
                    nextCard(now: tl.date)
                    LiveTrainsCard(planner: planner)
                    if let type = planner.type(for: today) {
                        dayPlanCard(type: type, day: today, now: tl.date)
                    } else {
                        Text("No commute today. Enjoy the weekend.")
                            .font(.daily(.subheadline).weight(.semibold))
                            .foregroundStyle(Palette.muted)
                            .card()
                    }
                }
                .padding(16)
            }
            .background(Palette.bg.ignoresSafeArea())
        }
        .sheet(isPresented: $showSettings) {
            CommuteSettingsView()
        }
        .sheet(item: $stepEdit) { edit in
            StepDayEditor(edit: edit)
        }
        .sheet(item: $editingRoutine) { type in
            NavigationStack {
                RoutineEditorView(type: type)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { editingRoutine = nil }
                        }
                    }
            }
        }
    }

    private func header(now: Date) -> some View {
        HStack(alignment: .bottom) {
            ScreenHeader(eyebrow: now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                         title: "Commute")
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.daily(.title3))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Commute settings")
        }
    }

    private func setType(_ type: DayType, on day: Date) {
        let key = DayKey.of(day)
        if let existing = overrides.first(where: { $0.dayKey == key }) {
            existing.typeRaw = type.rawValue
        } else {
            context.insert(DayTypeOverride(dayKey: key, typeRaw: type.rawValue))
        }
    }

    // MARK: Next departure

    /// The next time you need to walk out the door, today or on a later day.
    private func nextDeparture(now: Date) -> TimelineBlock? {
        let cal = Calendar.current
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) else { continue }
            let next = planner.blocks(for: day, lunchNote: nil, dinnerNote: nil)
                .filter { $0.isDeparture }
                .first { ($0.leaveBy ?? $0.start) > now.addingTimeInterval(-2 * 60) }
            if let next { return next }
        }
        return nil
    }

    private func nextCard(now: Date) -> some View {
        let block = nextDeparture(now: now)
        let leaveAt = block.map { $0.leaveBy ?? $0.start }
        let minutes = leaveAt.map { Int($0.timeIntervalSince(now) / 60) } ?? 0
        let isToday = block.map { Calendar.current.isDateInToday($0.start) } ?? true

        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: isToday ? "Next up" : "Next up · " + (block?.start.formatted(.dateTime.weekday(.wide)) ?? ""),
                         color: Palette.onAccent.opacity(0.85))
            if let block, let leaveAt {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text((block.isEstimate ? "~" : "") + block.start.formatted(date: .omitted, time: .shortened))
                            .font(.daily(size: 34, weight: .heavy))
                        Text(block.title)
                            .font(.daily(.subheadline).weight(.semibold))
                        Text(block.subtitle)
                            .font(.daily(.footnote))
                            .opacity(0.85)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(minutes <= 0 ? "Leave" : "Leave in").font(.daily(.caption)).opacity(0.85)
                        Text(minutes <= 0 ? "now" : durationLabel(minutes))
                            .font(.daily(size: 24, weight: .heavy))
                        Text("at " + leaveAt.formatted(date: .omitted, time: .shortened))
                            .font(.daily(.caption))
                            .opacity(0.85)
                    }
                }
                if block.isEstimate {
                    Text("Estimated. Add times to this timetable in Commute settings for exact departures.")
                        .font(.daily(.caption))
                        .opacity(0.85)
                }
                if minutes > -5 && minutes < 180 && WidgetSync.canShowLiveActivities {
                    Button {
                        Task {
                            await WidgetSync.startCountdown(title: block.title, subtitle: block.subtitle,
                                                            departure: block.start, leaveBy: leaveAt, symbol: block.symbol)
                        }
                    } label: {
                        Label("Show countdown on Lock Screen", systemImage: "lock.iphone")
                            .font(.daily(.footnote).weight(.bold))
                            .foregroundStyle(Palette.commute)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(Palette.onAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Nothing scheduled this week.")
                    .font(.daily(.headline))
            }
        }
        .foregroundStyle(Palette.onAccent)
        .card(padding: 18, fill: Palette.commute)
    }

    private func durationLabel(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let days = minutes / 1440
        if days >= 1 { return "\(days)d \((minutes % 1440) / 60)h" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    // MARK: Today's plan

    private func dayPlanCard(type: DayType, day: Date, now: Date) -> some View {
        let legs = planner.blocks(for: day, lunchNote: nil, dinnerNote: nil)
            .filter { $0.routineType != nil }
        let changed = Routines.overrides(for: DayKey.of(day))

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Today · " + type.title)
                Spacer()
                Button("Edit routine") { editingRoutine = type }
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.commuteText)
            }
            ForEach(legs) { leg in
                let past = (leg.end ?? leg.start) < now
                Button {
                    stepEdit = StepDayEdit(block: leg, day: day)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: leg.symbol)
                            .font(.daily(size: 15, weight: .semibold))
                            .foregroundStyle(leg.category.color)
                            .frame(width: 32, height: 32)
                            .background(Palette.circle, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(leg.title)
                                .font(.daily(.subheadline).weight(.bold))
                                .foregroundStyle(past ? Palette.faint : Palette.ink)
                            if !leg.subtitle.isEmpty {
                                Text(leg.subtitle)
                                    .font(.daily(.caption))
                                    .foregroundStyle(Palette.muted)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text((leg.isEstimate ? "~" : "") + leg.start.formatted(date: .omitted, time: .shortened))
                                .font(.daily(.subheadline).weight(.heavy).monospacedDigit())
                                .foregroundStyle(past ? Palette.faint : Palette.ink)
                            if changed[leg.id] != nil {
                                Text("changed")
                                    .font(.daily(.caption2).weight(.bold))
                                    .foregroundStyle(Palette.gymText)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ForEach(skippedSteps(type: type, day: day)) { step in
                Button {
                    Routines.setOverride(nil, step: step.id, dayKey: DayKey.of(day))
                    Pref.bump()
                } label: {
                    Label("Skipped: \(step.title) · bring it back", systemImage: "arrow.uturn.backward")
                        .font(.daily(.caption).weight(.semibold))
                        .foregroundStyle(Palette.commuteText)
                }
                .buttonStyle(.plain)
            }
            Text("Tap a step to change it just for today.")
                .font(.daily(.caption))
                .foregroundStyle(Palette.faint)
        }
        .card()
    }

    private func skippedSteps(type: DayType, day: Date) -> [RoutineStep] {
        let changed = Routines.overrides(for: DayKey.of(day))
        return Routines.steps(for: type).filter { changed[$0.id]?.skipped == true }
    }
}

/// Live departures for a commute step: the step you opened, else the next step today with live stops,
/// else (older setups) your home station toward Sunnyvale in the morning and back later.
struct LiveTrainsCard: View {
    let planner: DayPlanner
    var stepID: String? = nil
    /// The day the step is on; live times only make sense for today.
    var day: Date = .now

    @AppStorage(Pref.revision) private var revision = 0

    private var picked: (route: TransitRoute, title: String?)? {
        let now = Date()
        let nowMinutes = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now)
        if stepID != nil && !Calendar.current.isDateInToday(day) { return nil }
        if let type = planner.type(for: now) {
            let resolved = RoutineResolver.resolve(Routines.steps(for: type),
                                                   overrides: Routines.overrides(for: DayKey.of(now)))
            if let stepID {
                if let r = resolved.first(where: { $0.step.id == stepID }),
                   let route = r.step.timetableID.flatMap({ Timetables.get($0)?.liveRoute }), route.isUsable {
                    return (route, nil)
                }
                return nil
            }
            for r in resolved where r.start >= nowMinutes - 5 {
                if let route = r.step.timetableID.flatMap({ Timetables.get($0)?.liveRoute }), route.isUsable {
                    return (route, nil)
                }
            }
        }
        guard stepID == nil else { return nil }
        let legacy = TransitRoute.legacy(nowMinutes < 12 * 60 ? .homeToWork : .sunnyvaleToHome)
        return legacy.flatMap { $0.isUsable ? ($0, nil) : nil }
    }

    var body: some View {
        let _ = revision
        if let picked {
            LiveDeparturesCard(route: picked.route, title: picked.title)
        }
    }
}
