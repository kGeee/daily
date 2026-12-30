#if os(iOS)
import SwiftUI
import SwiftData

/// How you travel, all in one place.
struct OneCommuteSettingsPage: View {
    @AppStorage(Pref.revision) private var revision = 0
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage(Pref.reminderLead) private var reminderLead = Pref.reminderLeadDefault
    @AppStorage("nowLiveActivity", store: SharedStore.defaults) private var onLockScreen = true
    @AppStorage(OneThing.commuteKey) private var showCommute = true
    @State private var editing: OneCommuteEdit?
    @State private var toast: OneToast?

    /// The order they're drawn in; working from home is set per day in the week.
    private let ways: [CommuteMode] = [.shuttle, .train, .bus, .drive, .bike]

    var body: some View {
        // Settings live outside SwiftUI: these two redraw the page when they change.
        let _ = revision
        let _ = pattern
        let mix = DayMix.load()
        OnePage("Commute") {
            OneTitle("How you travel")
            chips(mix)
            if !mix.hasTrips { week(mix) }
            details(mix)
            switches
            OneCard {
                NavigationLink {
                    CommuteSettingsView(embedded: true).oneBar(.paper)
                } label: {
                    OneRow("Everything else", detail: "Door to door routes, stops and live times", symbol: "slider.horizontal.3")
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $editing) { edit in
            OneCommuteEditSheet(edit: edit, mix: mix) { undo in toast = OneToast("Saved", undo: undo) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .oneToast($toast)
    }

    // MARK: How you travel

    private func chips(_ mix: OneWeekMix) -> some View {
        OneCommuteChips(spacing: 8) {
            ForEach(ways) { mode in
                OneChip(title(mode, mix), symbol: mode.symbol, isOn: mix.modes.contains(mode)) { toggle(mode, mix) }
            }
        }
    }

    private func title(_ mode: CommuteMode, _ mix: OneWeekMix) -> String {
        switch mode {
        case .train: return OneCommute.trainName(mix)
        case .bike: return "Walk or bike"
        default: return OneWeekMix.name(of: mode)
        }
    }

    private func toggle(_ mode: CommuteMode, _ mix: OneWeekMix) {
        let on = mix.modes.contains(mode)
        let modes = on ? mix.modes.filter { $0 != mode } : mix.modes + [mode]
        let undo = DayMix.undoable { DayMix.setModes(modes) }
        toast = OneToast(title(mode, mix) + (on ? " is off" : " is on"), undo: undo)
    }

    /// Only while no day has a trip yet; after that it's on the commute page.
    @ViewBuilder
    private func week(_ mix: OneWeekMix) -> some View {
        OneTitle("Your week")
        OneCard {
            OneTravelGrid(mix: mix, today: DayPlanner.patternIndex(forWeekday: Calendar.current.component(.weekday, from: Date())),
                          toast: $toast)
        }
    }

    // MARK: Times and walks

    private struct Detail: Identifiable {
        enum Target {
            case sheet(OneCommuteEdit)
            case timetable(Timetable)
            case routes
        }
        var id: String
        var title: String
        var detail: String
        var symbol: String
        var target: Target
    }

    @ViewBuilder
    private func details(_ mix: OneWeekMix) -> some View {
        let rows = detailRows(mix)
        if !rows.isEmpty {
            OneCard {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { OneDivider() }
                    detailRow(row)
                }
            }
        }
    }

    @ViewBuilder
    private func detailRow(_ row: Detail) -> some View {
        let label = OneRow(row.title, detail: row.detail, symbol: row.symbol)
        switch row.target {
        case .sheet(let edit):
            Button { editing = edit } label: { label }.buttonStyle(.plain)
        case .timetable(let table):
            NavigationLink { timetable(table) } label: { label }.buttonStyle(.plain)
        case .routes:
            NavigationLink { CommutePlannerView().oneBar(.paper) } label: { label }.buttonStyle(.plain)
        }
    }

    private func detailRows(_ mix: OneWeekMix) -> [Detail] {
        let on = ways.filter { mix.modes.contains($0) }
        return on.flatMap { times($0, mix) } + on.compactMap { walk($0, mix) }
    }

    private func times(_ mode: CommuteMode, _ mix: OneWeekMix) -> [Detail] {
        switch mode {
        case .shuttle:
            let out = mix.shuttleTimes.out ?? mix.answers.shuttleOut
            let text = ClockTime(minutes: out).label + " there, " + ClockTime(minutes: mix.shuttleHome).label + " back"
            return [Detail(id: "shuttle", title: "Shuttle times", detail: mix.knows(.shuttle) ? text : "Add when it leaves",
                           symbol: mode.symbol, target: .sheet(.shuttle))]
        case .train:
            var ids = mix.timetables.out
            for id in mix.timetables.back where !ids.contains(id) { ids.append(id) }
            let tables = ids.compactMap { Timetables.get($0) }
            if tables.isEmpty {
                return [Detail(id: "routes", title: "Find your " + (title(mode, mix) == "Train" ? "train" : title(mode, mix)),
                               detail: "From home to work, with times", symbol: mode.symbol, target: .routes)]
            }
            return tables.map { table in
                let count = Timetables.times(table.id).count
                return Detail(id: table.id, title: table.name,
                              detail: count == 0 ? "Add the times you take" : "\(count) time" + (count == 1 ? "" : "s"),
                              symbol: mode.symbol, target: .timetable(table))
            }
        case .bus, .drive, .bike:
            let known: Int? = mix.knows(mode) ? OneCommuteEdit.minutes(mode).value(in: mix) : nil
            return [Detail(id: mode.rawValue, title: OneCommuteEdit.minutes(mode).title,
                           detail: known.map { "\($0) minutes" } ?? "Add how long it takes",
                           symbol: mode.symbol, target: .sheet(.minutes(mode)))]
        case .remote:
            return []
        }
    }

    private func walk(_ mode: CommuteMode, _ mix: OneWeekMix) -> Detail? {
        guard [.shuttle, .train, .bus].contains(mode), let minutes = mix.walk(for: mode) else { return nil }
        return Detail(id: "walk-" + mode.rawValue, title: OneCommuteEdit.walk(mode).title,
                      detail: minutes == 0 ? "Right outside" : "\(minutes) minutes", symbol: "figure.walk", target: .sheet(.walk(mode)))
    }

    private func timetable(_ table: Timetable) -> some View {
        TimetableEditorView(timetable: table) { updated in
            // Start from what's stored: the editor may have added a return trip.
            var list = Timetables.all
            guard let index = list.firstIndex(where: { $0.id == updated.id }) else { return }
            list[index] = updated
            Timetables.save(list)
            Pref.bump()
        }
        .oneBar(.paper)
    }

    // MARK: Switches

    private var switches: some View {
        OneCard {
            OneSwitch("Tell me when to leave", detail: remindersOn ? "\(reminderLead) minutes before" : nil, isOn: reminders)
            if remindersOn {
                OneDivider()
                lead
            }
            OneDivider()
            OneSwitch("Lock Screen countdown", detail: "What’s on now and what’s next", isOn: lockScreen)
            OneDivider()
            OneSwitch("Show commute on Today", isOn: $showCommute)
        }
    }

    private var lead: some View {
        OneRow("How early") {
            Menu {
                ForEach([0, 5, 10, 15, 20, 30], id: \.self) { minutes in
                    Button("\(minutes) minutes") { reminderLead = minutes; Pref.bump() }
                }
            } label: {
                Text("\(reminderLead) min")
                    .font(.daily(size: 15, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 15)
                    .frame(minHeight: 44)
                    .background(Palette.card2, in: Capsule())
            }
            .accessibilityLabel("How early, \(reminderLead) minutes")
        }
    }

    private var reminders: Binding<Bool> {
        Binding(get: { remindersOn }, set: { on in
            guard on else {
                remindersOn = false
                return
            }
            Task {
                let allowed = await Reminders.requestPermission()
                remindersOn = allowed
                if !allowed { toast = OneToast("Turn on notifications for Daily in the Settings app") }
            }
        })
    }

    private var lockScreen: Binding<Bool> {
        Binding(get: { onLockScreen }, set: { on in
            onLockScreen = on
            if on, !WidgetSync.canShowLiveActivities {
                toast = OneToast("Turn on Live Activities for Daily in the Settings app")
            }
            Task { await NowActivity.sync() }
        })
    }
}

// MARK: - Changing one thing

/// What a small sheet changes.
enum OneCommuteEdit: Identifiable {
    case shuttle
    case minutes(CommuteMode)
    case walk(CommuteMode)

    var id: String {
        switch self {
        case .shuttle: return "shuttle"
        case .minutes(let mode): return "minutes-" + mode.rawValue
        case .walk(let mode): return "walk-" + mode.rawValue
        }
    }

    var title: String {
        switch self {
        case .shuttle: return "Shuttle times"
        case .minutes(.drive): return "The drive"
        case .minutes(.bike): return "The walk or ride"
        case .minutes: return "The bus ride"
        case .walk(.shuttle): return "Walk to the stop"
        case .walk(.train): return "Walk to the station"
        case .walk: return "Walk to the bus"
        }
    }

    func value(in mix: OneWeekMix) -> Int {
        switch self {
        case .shuttle: return mix.answers.shuttleRide
        case .minutes(.drive): return mix.answers.driveMinutes
        case .minutes(.bike): return mix.answers.bikeMinutes
        case .minutes: return mix.answers.busRide
        case .walk(let mode): return mix.walk(for: mode) ?? 0
        }
    }
}

struct OneCommuteEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let edit: OneCommuteEdit
    /// Gets the way back once it's saved.
    let onSave: (@escaping () -> Void) -> Void
    @State private var minutes: Int
    @State private var out: Int
    @State private var home: Int

    init(edit: OneCommuteEdit, mix: OneWeekMix, onSave: @escaping (@escaping () -> Void) -> Void) {
        self.edit = edit
        self.onSave = onSave
        _minutes = State(initialValue: edit.value(in: mix))
        _out = State(initialValue: mix.shuttleTimes.out ?? mix.answers.shuttleOut)
        _home = State(initialValue: mix.shuttleHome)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                OneSheetHeader(edit.title, detail: note)
                if case .shuttle = edit {
                    shuttle
                } else {
                    stepper
                }
                Button("Save") { save() }
                    .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
    }

    private var note: String {
        switch edit {
        case .shuttle: return "For every day you take it."
        case .minutes: return "Door to door, on a usual day."
        case .walk: return "Daily takes this off when it says when to leave."
        }
    }

    private var shuttle: some View {
        OneCard {
            TimeField(title: "Leaves for work", minutes: $out).frame(minHeight: 58)
            OneDivider()
            TimeField(title: "Leaves for home", minutes: $home).frame(minHeight: 58)
            OneDivider()
            MinutesStepper(title: "The ride", minutes: $minutes, range: 5...180).frame(minHeight: 58)
        }
        .font(.daily(size: 17, weight: .bold))
        .foregroundStyle(Palette.ink)
    }

    private var stepper: some View {
        HStack {
            round("minus", label: "Less", by: -step)
            Spacer()
            Text("\(minutes) min")
                .font(.daily(size: 46, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Spacer()
            round("plus", label: "More", by: step)
        }
    }

    /// Walks are short, so they move a minute at a time.
    private var step: Int {
        if case .walk = edit { return 1 }
        return 5
    }

    private func round(_ symbol: String, label: String, by amount: Int) -> some View {
        Button {
            withAnimation(.snappy) { minutes = min(max(minutes + amount, step == 1 ? 0 : 5), 180) }
        } label: {
            Image(systemName: symbol)
                .font(.daily(size: 20, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 58, height: 58)
                .background(Palette.card, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func save() {
        let minutes = self.minutes, out = self.out, home = self.home
        let undo = DayMix.undoable {
            switch edit {
            case .shuttle: DayMix.setShuttle(out: out, home: home, ride: minutes)
            case .minutes(let mode): DayMix.setMinutes(minutes, for: mode)
            case .walk(let mode): DayMix.setWalk(minutes, for: mode)
            }
        }
        onSave(undo)
        dismiss()
    }
}

// MARK: - Chips that wrap

/// Lays chips out in rows, starting a new one when they no longer fit.
private struct OneCommuteChips: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let spots = place(subviews, width: width)
        let right = spots.map(\.maxX).max() ?? 0
        let bottom = spots.map(\.maxY).max() ?? 0
        return CGSize(width: proposal.width ?? right, height: bottom)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + spot.minX, y: bounds.minY + spot.minY),
                       proposal: ProposedViewSize(spot.size))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var spots: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            spots.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            row = max(row, size.height)
        }
        return spots
    }
}
#endif
