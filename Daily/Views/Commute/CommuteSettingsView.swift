import SwiftUI
import SwiftData

/// Everything about getting to and from work: routines for each kind of day, the usual week,
/// one-off day changes, timetables, live Caltrain and reminders.
struct CommuteSettingsView: View {
    /// True when pushed inside another settings screen (no own NavigationStack / Done button).
    var embedded = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var overrides: [DayTypeOverride]
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage(Pref.reminderLead) private var reminderLead = Pref.reminderLeadDefault
    @AppStorage(Pref.liveStationName) private var liveStationName = ""
    @AppStorage(Pref.revision) private var revision = 0
    @State private var key511 = Keychain.read(Keychain.fiveOneOne) ?? ""
    @State private var timetables: [Timetable] = Timetables.all

    private var planner: DayPlanner { DayPlanner(pattern: pattern, overrides: overrides) }

    var body: some View {
        if embedded {
            form
        } else {
            NavigationStack {
                form
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }

    private var form: some View {
        let _ = revision
        return Form {
            Section {
                NavigationLink {
                    CommutePlannerView()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Find routes from home to work", systemImage: "map.fill")
                            .font(.daily(.body).weight(.semibold))
                        Text(SavedPlaces.home.isSet && SavedPlaces.work.isSet
                             ? SavedPlaces.home.label + " ⇄ " + SavedPlaces.work.label
                             : "Add your addresses to compare bus, train and walking routes")
                            .font(.daily(.caption))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                    }
                }
            } header: {
                Text("Door to door")
            }

            Section {
                ForEach(DayType.allCases) { type in
                    NavigationLink {
                        RoutineEditorView(type: type)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Circle().fill(type.color).frame(width: 8, height: 8)
                                Text(type.title).font(.daily(.body).weight(.semibold))
                            }
                            Text(routineSummary(type))
                                .font(.daily(.caption))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(2)
                        }
                    }
                }
            } header: {
                Text("Your routines")
            } footer: {
                Text("What you do on each kind of day, step by step: shuttle, VTA, Caltrain, gym, hanging out. Tap one to change times or steps.")
            }

            Section {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { weekday in
                    Picker(weekdayName(weekday), selection: Binding<DayType?>(
                        get: { planner.usualType(forWeekday: weekday) },
                        set: { pattern = DayPlanner.updating(pattern: pattern, weekday: weekday, to: $0) }
                    )) {
                        ForEach(DayType.allCases) { t in Text(t.title).tag(Optional(t)) }
                        Text("Day off").tag(DayType?.none)
                    }
                }
            } header: {
                Text("Your usual week")
            } footer: {
                Text("Want different kinds of day (driving, another train line, a gym day)? Settings → Set up my days again.")
            }

            Section {
                ForEach(thisWeek, id: \.self) { day in
                    Picker(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), selection: Binding<DayType?>(
                        get: { planner.type(for: day) },
                        set: { setType($0, on: day) }
                    )) {
                        ForEach(DayType.allCases) { t in Text(t.title).tag(Optional(t)) }
                        Text("Day off").tag(DayType?.none)
                    }
                }
            } header: {
                Text("This week")
            } footer: {
                Text("Changes here only affect that one day.")
            }

            Section {
                ForEach(timetables) { table in
                    NavigationLink {
                        TimetableEditorView(timetable: table) { updated in
                            // Start from what's stored: the editor may have added a return trip.
                            var list = Timetables.all
                            if let index = list.firstIndex(where: { $0.id == updated.id }) {
                                list[index] = updated
                                Timetables.save(list)
                                timetables = list
                                Pref.bump()
                            }
                        }
                    } label: {
                        HStack {
                            Text(table.name)
                            Spacer()
                            Text("\(Timetables.times(table.id).count) times").foregroundStyle(Palette.muted)
                        }
                    }
                }
                .onDelete { offsets in
                    let builtIn = Set(Timetable.defaults.map { $0.id })
                    let removable = offsets.filter { !builtIn.contains(timetables[$0].id) }
                    timetables.remove(atOffsets: IndexSet(removable))
                    Timetables.save(timetables)
                }
                Button("Add a timetable") {
                    let table = Timetable(id: UUID().uuidString, name: "New timetable")
                    timetables.append(table)
                    Timetables.save(timetables)
                }
            } header: {
                Text("Timetables")
            } footer: {
                Text("Departure times for Caltrain, VTA, a shuttle or anything else. Pick a timetable's stops to get live times and fill it from the schedule. Routine steps can pick the next one automatically.")
            }

            Section {
                SecureField("511.org API key", text: $key511)
                    .noAutocapitalization()
                    .autocorrectionDisabled()
                    .onChange(of: key511) { _, newValue in
                        Keychain.save(newValue, account: Keychain.fiveOneOne)
                    }
                NavigationLink {
                    StationPickerView()
                } label: {
                    HStack {
                        Text("Home station")
                        Spacer()
                        Text(liveStationName.isEmpty ? "Choose" : liveStationName).foregroundStyle(Palette.muted)
                    }
                }
                if let url = URL(string: "https://511.org/open-data/token") {
                    Link("Get a free 511 key", destination: url)
                }
            } header: {
                Text("Live Caltrain")
            } footer: {
                Text("The key turns on live times for every timetable with stops picked (Caltrain, VTA, BART, Muni and more), in either direction. The home station is used by the original Caltrain timetables.")
            }

            Section {
                Toggle("Remind me before I need to leave", isOn: Binding(
                    get: { remindersOn },
                    set: { newValue in
                        if newValue {
                            Task { remindersOn = await Reminders.requestPermission() }
                        } else {
                            remindersOn = false
                        }
                    }
                ))
                MinutesStepper(title: "How early", minutes: $reminderLead, range: 0...60)
            } header: {
                Text("Reminders")
            } footer: {
                Text("Also reminds you about Sunday meal prep, wind-down, packing your gym bag, and your own events.")
            }
        }
        .navigationTitle("Commute")
        .inlineNavigationTitle()
        .onAppear { timetables = Timetables.all }
        .onDisappear { Pref.bump() }
    }

    private let weekdays = [2, 3, 4, 5, 6]

    private func weekdayName(_ weekday: Int) -> String {
        Calendar.current.weekdaySymbols[weekday - 1]
    }

    private var thisWeek: [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let start = cal.dateInterval(of: .weekOfYear, for: today)?.start else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
            .filter { (2...6).contains(cal.component(.weekday, from: $0)) && $0 >= today }
    }

    private func setType(_ type: DayType?, on day: Date) {
        let key = DayKey.of(day)
        let raw = type?.rawValue ?? DayPlanner.off
        if let existing = overrides.first(where: { $0.dayKey == key }) {
            existing.typeRaw = raw
        } else {
            context.insert(DayTypeOverride(dayKey: key, typeRaw: raw))
        }
    }

    private func routineSummary(_ type: DayType) -> String {
        RoutineResolver.resolve(Routines.steps(for: type))
            .filter { $0.step.isDeparture || $0.step.kind == .gym || $0.step.kind == .hangout }
            .map { ($0.isEstimate ? "~" : "") + ClockTime(minutes: $0.start).label + " " + $0.step.title }
            .joined(separator: " · ")
    }
}

// MARK: - Routine editor

struct RoutineEditorView: View {
    let type: DayType
    @State private var steps: [RoutineStep] = []
    @State private var confirmReset = false

    var body: some View {
        let resolved = Dictionary(RoutineResolver.resolve(steps).map { ($0.step.id, $0) }, uniquingKeysWith: { first, _ in first })

        List {
            Section {
                ForEach(steps) { step in
                    NavigationLink {
                        StepEditorView(step: step, isNew: false) { updated in
                            if let index = steps.firstIndex(where: { $0.id == updated.id }) {
                                steps[index] = updated
                                persist()
                            }
                        } onDelete: {
                            steps.removeAll { $0.id == step.id }
                            persist()
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: step.kind.symbol)
                                .foregroundStyle(step.kind.category.color)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.title).font(.daily(.body).weight(.semibold))
                                Text(describe(step))
                                    .font(.daily(.caption))
                                    .foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            if let r = resolved[step.id] {
                                Text((r.isEstimate ? "~" : "") + ClockTime(minutes: r.start).label)
                                    .font(.daily(.subheadline).weight(.bold).monospacedDigit())
                                    .foregroundStyle(Palette.ink)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    steps.remove(atOffsets: offsets)
                    persist()
                }
                .onMove { from, to in
                    steps.move(fromOffsets: from, toOffset: to)
                    persist()
                }
                NavigationLink {
                    TripBuilderView(type: type) {
                        steps = Routines.steps(for: type)
                    }
                } label: {
                    Label("Plan a trip (train, light rail, bus…)", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                }
                NavigationLink {
                    CommutePlannerView(type: type)
                } label: {
                    Label("Find a route from your address", systemImage: "map.fill")
                }
                NavigationLink {
                    StepEditorView(step: RoutineStep(title: "", kind: .vta, time: 17 * 60), isNew: true) { added in
                        steps.append(added)
                        persist()
                    } onDelete: {}
                } label: {
                    Label("Add a step", systemImage: "plus.circle.fill")
                }
            } footer: {
                Text("Steps run in order. A step set to \"right after the previous step\" or \"next departure after the previous step\" moves automatically when an earlier step changes. Times shown are for today.")
            }

            Section {
                Button("Reset to the default routine", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle(type.title)
        .inlineNavigationTitle()
        #if os(iOS)
        .toolbar { EditButton() }
        #endif
        .onAppear { steps = Routines.steps(for: type) }
        .confirmationDialog("Reset \(type.title)?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                Routines.reset(type)
                steps = Routines.steps(for: type)
                Pref.bump()
            }
        }
    }

    private func persist() {
        Routines.save(steps, for: type)
        Pref.bump()
    }

    private func describe(_ step: RoutineStep) -> String {
        var parts: [String] = [step.kind.title]
        switch step.timing {
        case .fixed: break
        case .afterPrevious: parts.append(step.gap > 0 ? "\(step.gap) min after previous" : "after previous")
        case .firstAfter:
            parts.append("next on " + Timetables.name(step.timetableID ?? ""))
        case .lastBefore:
            parts.append("last on " + Timetables.name(step.timetableID ?? "") + " by " + ClockTime(minutes: step.time).label)
        case .inTimeForNext:
            parts.append(step.timetableID.map { "last on " + Timetables.name($0) + " that makes the next step" }
                         ?? "in time for the next step")
        }
        if let end = step.endTime {
            parts.append("until " + ClockTime(minutes: end).label)
        } else if step.duration > 0 {
            parts.append("\(step.duration) min")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Step editor

struct StepEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    let onSave: (RoutineStep) -> Void
    let onDelete: () -> Void
    @State private var step: RoutineStep
    @State private var hasEndTime: Bool

    init(step: RoutineStep, isNew: Bool, onSave: @escaping (RoutineStep) -> Void, onDelete: @escaping () -> Void) {
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
        _step = State(initialValue: step)
        _hasEndTime = State(initialValue: step.endTime != nil)
    }

    private var timetables: [Timetable] { Timetables.all }

    var body: some View {
        Form {
            Section {
                TextField("What is it? (e.g. VTA to Mountain View)", text: $step.title)
                Picker("Type", selection: $step.kind) {
                    ForEach(StepKind.allCases) { kind in
                        Label(kind.title, systemImage: kind.symbol).tag(kind)
                    }
                }
                .onChange(of: step.kind) { _, kind in
                    if isNew { step.isDeparture = kind.isTransit }
                }
                TextField("Note (stop, station, place)", text: $step.note)
            }

            Section {
                Picker("When", selection: $step.timing) {
                    ForEach(StepTiming.allCases) { t in Text(t.title).tag(t) }
                }
                switch step.timing {
                case .fixed:
                    TimeField(title: "Time", minutes: $step.time)
                case .afterPrevious:
                    MinutesStepper(title: "Gap after previous", minutes: $step.gap, range: 0...120)
                case .firstAfter:
                    timetablePicker
                    Toggle("Right after the previous step", isOn: $step.readyAfterPrevious)
                    if !step.readyAfterPrevious {
                        TimeField(title: "Ready at", minutes: $step.time)
                    }
                case .lastBefore:
                    timetablePicker
                    TimeField(title: "Leaves no later than", minutes: $step.time)
                case .inTimeForNext:
                    Picker("Timetable", selection: Binding(
                        get: { step.timetableID ?? "" },
                        set: { step.timetableID = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("None (walk, drive, bike)").tag("")
                        ForEach(timetables) { t in Text(t.name).tag(t.id) }
                    }
                    MinutesStepper(title: "Buffer before the next step", minutes: $step.gap, range: 0...60, step: 1)
                }
            } header: {
                Text("Timing")
            } footer: {
                Text(timingHelp)
            }

            Section("How long") {
                Toggle("Ends at a set time", isOn: $hasEndTime)
                if hasEndTime {
                    TimeField(title: "Ends at", minutes: Binding(
                        get: { step.endTime ?? (step.time + 60) },
                        set: { step.endTime = $0 }
                    ))
                } else {
                    MinutesStepper(title: "Takes", minutes: $step.duration, range: 0...300)
                }
            }

            Section {
                Toggle("It's a departure", isOn: $step.isDeparture)
                if step.isDeparture {
                    MinutesStepper(title: "Time to get to the stop", minutes: $step.walkMinutes, range: 0...60)
                }
            } footer: {
                Text("Departures get a \"leave by\" time, the Lock Screen countdown and reminders.")
            }

            if !isNew {
                Section {
                    Button("Delete step", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(isNew ? "New step" : "Edit step")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var saved = step
                    if !hasEndTime { saved.endTime = nil } else if saved.endTime == nil { saved.endTime = saved.time + 60 }
                    if saved.usesTimetable && saved.timetableID == nil { saved.timetableID = timetables.first?.id }
                    if saved.title.trimmingCharacters(in: .whitespaces).isEmpty { saved.title = saved.kind.title }
                    onSave(saved)
                    dismiss()
                }
            }
        }
    }

    private var timetablePicker: some View {
        Picker("Timetable", selection: Binding(
            get: { step.timetableID ?? timetables.first?.id ?? "" },
            set: { step.timetableID = $0 }
        )) {
            ForEach(timetables) { t in Text(t.name).tag(t.id) }
        }
    }

    private var timingHelp: String {
        switch step.timing {
        case .fixed: return "Always at this time."
        case .afterPrevious: return "Starts when the step before it ends, so it moves if that one changes."
        case .firstAfter: return "Picks the first time on the timetable you can make. With no times saved yet, it shows an estimate (~)."
        case .lastBefore: return "Picks the latest time on the timetable that still leaves by this time, like a morning train that gets you to work on time."
        case .inTimeForNext: return "Works backwards from the step after it: the latest departure that, after the ride and the buffer, still makes it. Chain a train and light rail before Work and both line up."
        }
    }
}

// MARK: - Timetable editor

struct TimetableEditorView: View {
    let onSave: (Timetable) -> Void
    @State private var table: Timetable
    @AppStorage private var raw: String

    init(timetable: Timetable, onSave: @escaping (Timetable) -> Void) {
        self.onSave = onSave
        _table = State(initialValue: timetable)
        _raw = AppStorage(wrappedValue: "", Timetables.timesKey(timetable.id))
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $table.name)
            }
            TimetableLiveSection(table: $table, raw: $raw)
            TrainTimesSection(title: "Departure times",
                              footer: "Swipe left to remove one. Add the ones you actually take.",
                              raw: $raw,
                              suggested: ClockTime(17, 0))
        }
        .navigationTitle(table.name)
        .inlineNavigationTitle()
        .onDisappear {
            onSave(table)
            Pref.bump()
        }
    }
}

// MARK: - Change one step for one day

struct StepDayEdit: Identifiable {
    let block: TimelineBlock
    let day: Date
    var id: String { block.id + DayKey.of(day) }
}

/// One-day changes to a routine step: opens the shared block detail sheet.
struct StepDayEditor: View {
    let edit: StepDayEdit

    init(edit: StepDayEdit) {
        self.edit = edit
    }

    var body: some View {
        BlockDetailSheet(block: edit.block, day: edit.day)
    }
}
