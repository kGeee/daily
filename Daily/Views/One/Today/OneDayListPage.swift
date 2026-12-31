#if os(iOS)
import SwiftUI
import SwiftData

/// Today in order, with free time marked.
struct OneDayListPage: View {
    @Environment(\.modelContext) private var context
    @Environment(OneShell.self) private var shell: OneShell?

    @State private var showDone = false
    @State private var showAdd = false
    @State private var showFocus = false
    /// "Focus" in the add sheet: the page opens once that sheet has closed.
    @State private var focusAfterAdd = false
    @State private var swapping: MealSlot?
    @State private var logDraft: LogDraft?
    /// "Log something else" in the swap list: opens once that sheet has closed.
    @State private var draftAfterSwap: LogDraft?
    @State private var leftovers: LeftoversDraft?
    @State private var toast: OneToast?

    var body: some View {
        OneScope { data in page(data) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: {
                        Image(systemName: "plus")
                            .font(.daily(size: 17, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add to your day")
                }
            }
            .oneToast($toast)
            .navigationDestination(isPresented: $showFocus) { OneFocusPage() }
            .sheet(isPresented: $showDone) { OneDoneSheet() }
            .sheet(isPresented: $showAdd, onDismiss: {
                if focusAfterAdd { showFocus = true }
                focusAfterAdd = false
            }) {
                OneAddToDaySheet(day: Date(), onAdded: { toast = $0 }, onFocus: { focusAfterAdd = true })
            }
            .sheet(item: $swapping, onDismiss: {
                logDraft = draftAfterSwap
                draftAfterSwap = nil
            }) { slot in
                SwapMealSheet(slot: slot, day: Date()) { draftAfterSwap = LogDraft(slot: slot, source: .cooked) }
            }
            .sheet(item: $logDraft) { draft in LogMealSheet(draft: draft) }
            .sheet(item: $leftovers) { draft in
                LeftoversSheet(draft: draft, day: Date()).presentationDetents([.medium, .large])
            }
    }

    private func page(_ data: OneData) -> some View {
        let now = data.now
        let day = OneDayList.split(data.items(on: now), at: now)
        let allDay = CalendarSync.shared.allDay(on: now)
        return OnePage("Your " + now.formatted(.dateTime.weekday(.wide)), spacing: 12) {
            if !day.done.isEmpty { doneLine(day.done) }
            nowCard(day, data)
            if !allDay.isEmpty { OneNote("All day: " + allDay.joined(separator: ", ")) }
            list(day, data)
            if CalendarSync.shared.isShowing { calendarsLink }
        }
    }

    // MARK: Done

    private func doneLine(_ done: [OneThing.Item]) -> some View {
        Button { showDone = true } label: {
            HStack(spacing: 13) {
                OneCheck(on: true, color: Palette.ink)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(done.count) done").font(.daily(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                    Text(done.map(\.title).joined(separator: ", "))
                        .font(.daily(size: 14))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.down").font(.daily(size: 14, weight: .bold)).foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows what’s done")
    }

    // MARK: Now

    @ViewBuilder
    private func nowCard(_ day: OneDayList.Day, _ data: OneData) -> some View {
        if let item = day.now {
            opens(item, data, label: nowLabel(item.title, symbol: item.symbol, until: item.end,
                                              since: OneDayList.begins(item), fill: item.kind.listFill, now: data.now))
        } else if let until = OneDayList.freeUntil(day, now: data.now) {
            nowLabel("Free", symbol: "sun.max", until: until, since: nil, fill: Palette.spotQuiet, now: data.now)
        }
    }

    /// The colored card with the time left. `since` adds a bar for how far in you are.
    private func nowLabel(_ title: String, symbol: String, until: Date, since: Date?, fill: Color, now: Date) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 13) {
                Image(systemName: symbol).font(.daily(size: 20, weight: .semibold)).frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.daily(size: 20, weight: .bold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text("Until " + until.formatted(date: .omitted, time: .shortened)).font(.daily(size: 15)).opacity(0.9)
                }
                Spacer(minLength: 6)
                if until > now {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(timerInterval: now...until, countsDown: true)
                            .font(.daily(size: 24, weight: .bold).monospacedDigit())
                            .multilineTextAlignment(.trailing)
                            .fixedSize()
                        Text("left").font(.daily(size: 15)).opacity(0.9)
                    }
                }
            }
            if let since, until > since {
                progress(now.timeIntervalSince(since) / until.timeIntervalSince(since))
            }
        }
        .foregroundStyle(Palette.heroOn)
        .padding(18)
        .background(fill, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(Rectangle())
    }

    private func progress(_ part: Double) -> some View {
        let share = CGFloat(min(max(part, 0), 1))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.heroOn.opacity(0.22))
                Capsule().fill(Palette.heroOn).frame(width: max(geo.size.width * share, 7))
            }
        }
        .frame(height: 7)
        .accessibilityHidden(true)
    }

    // MARK: The rest

    @ViewBuilder
    private func list(_ day: OneDayList.Day, _ data: OneData) -> some View {
        let entries = OneDayList.entries(day, now: data.now)
        let blocks = data.blocks(on: data.now)
        if entries.isEmpty {
            OneNote("Nothing else today.")
        } else {
            OneCard {
                ForEach(entries) { entry in
                    switch entry {
                    case .gap(let gap): gapRow(gap)
                    case .item(let item): row(item, block: blocks.first { $0.id == item.id }, data)
                    }
                }
            }
        }
    }

    private func gapRow(_ gap: OneDayList.Gap) -> some View {
        Text(OneDayList.length(gap.minutes) + " free")
            .font(.daily(size: 14, weight: .bold))
            .foregroundStyle(Palette.muted)
            .padding(.leading, OneDayTime.width + 21)
            .frame(minHeight: 34)
    }

    @ViewBuilder
    private func row(_ item: OneThing.Item, block: TimelineBlock?, _ data: OneData) -> some View {
        if let slot = OneThing.mealSlot(of: item.id) {
            OneRow(item.title, detail: detail(item, block: block, data), lead: { OneDayLead(item: item) },
                   trail: { tick(slot, item, data) })
                .contextMenu {
                    Button("Skip") { skip(item, data) }
                }
        } else {
            opens(item, data, label: OneRow(item.title, detail: detail(item, block: block, data),
                                            lead: { OneDayLead(item: item) }, trail: { OneChevron() }))
        }
    }

    private func detail(_ item: OneThing.Item, block: TimelineBlock?, _ data: OneData) -> String {
        let now = data.now
        if let slot = OneThing.mealSlot(of: item.id) {
            return OneDayList.detail(item, protein: data.protein(of: item.title), isPlanned: data.isPlanned(slot, on: now),
                                     isEatingOut: data.plan(slot, on: now)?.isEatingOut == true)
        }
        let lifts = item.kind == .workout ? data.template(named: data.workoutName(on: now))?.exercises.count ?? 0 : 0
        return OneDayList.detail(item, lifts: lifts, hasEnd: block?.end != nil, fromCalendar: block?.calendarTitle != nil)
    }

    /// Wraps a row or the card so a tap opens the page behind it.
    @ViewBuilder
    private func opens<Label: View>(_ item: OneThing.Item, _ data: OneData, label: Label) -> some View {
        switch item.kind {
        case .workout, .meal:
            Button { shell?.tab = .gym } label: { label }.buttonStyle(.plain)
        case .ride:
            NavigationLink { OneCommutePage() } label: { label }.buttonStyle(.plain)
        case .work:
            NavigationLink { OneFocusPage() } label: { label }.buttonStyle(.plain)
        case .event:
            NavigationLink { OneEventPage(blockID: item.id, day: data.now) } label: { label }.buttonStyle(.plain)
        case .quiet:
            NavigationLink { OneDayTimesPage() } label: { label }.buttonStyle(.plain)
        }
    }

    // MARK: Ticking a meal

    private func tick(_ slot: MealSlot, _ item: OneThing.Item, _ data: OneData) -> some View {
        Button { eat(slot, data) } label: {
            Circle()
                .strokeBorder(Palette.food, lineWidth: 2.5)
                .frame(width: 26, height: 26)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, -9)
        .accessibilityLabel("Log " + item.title)
    }

    private func eat(_ slot: MealSlot, _ data: OneData) {
        switch MealLog.eat(slot, on: data.now, data: data, context: context) {
        case .logged(let text, let undo): toast = OneToast(text, undo: undo)
        case .leftovers(let draft): leftovers = draft
        case .eatingOut(let draft): logDraft = draft
        case .nothingPlanned: swapping = slot
        }
    }

    private func skip(_ item: OneThing.Item, _ data: OneData) {
        guard let undo = MealLog.skip(item.id, on: data.now, data: data, context: context) else { return }
        toast = OneToast(item.title + " skipped", undo: undo)
    }

    private var calendarsLink: some View {
        NavigationLink { OneCalendarsPage() } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar").font(.daily(size: 15, weight: .semibold))
                Text("Choose calendars").font(.daily(size: 15, weight: .bold))
            }
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Pieces of a row

extension OneThing.Kind {
    var listColor: Color {
        switch self {
        case .meal: return Palette.foodText
        case .workout: return Palette.gymText
        case .ride: return Palette.commuteText
        case .event: return Palette.general
        case .work, .quiet: return Palette.ink
        }
    }

    var listTint: Color {
        switch self {
        case .meal: return Palette.foodTint
        case .workout: return Palette.gymTint
        case .ride: return Palette.commuteTint
        case .event: return Palette.generalTint
        case .work, .quiet: return Palette.card2
        }
    }

    var listFill: Color {
        switch self {
        case .meal: return Palette.spotFood
        case .workout: return Palette.spotGym
        case .ride: return Palette.spotRide
        case .event: return Palette.spotEvent
        case .work, .quiet: return Palette.spotQuiet
        }
    }
}

/// The time at the start of a row.
struct OneDayTime: View {
    static let width: CGFloat = 60
    let date: Date

    var body: some View {
        Text(date.formatted(date: .omitted, time: .shortened))
            .font(.daily(size: 14, weight: .bold).monospacedDigit())
            .foregroundStyle(Palette.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: Self.width, alignment: .trailing)
    }
}

/// The time and the round symbol in front of something in the day.
struct OneDayLead: View {
    let item: OneThing.Item

    var body: some View {
        HStack(spacing: 10) {
            OneDayTime(date: item.start)
            OneIcon(item.symbol, color: item.kind.listColor, tint: item.kind.listTint)
        }
    }
}

// MARK: - Done today

/// What's finished, with a way to take a check back.
private struct OneDoneSheet: View {
    @Environment(\.modelContext) private var context
    @State private var toast: OneToast?

    var body: some View {
        OneScope { data in content(data) }
            .background(Palette.bg.ignoresSafeArea())
            .oneToast($toast)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }

    private func content(_ data: OneData) -> some View {
        let done = OneDayList.split(data.items(on: data.now), at: data.now).done
        return ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                OneSheetHeader("Done today")
                if done.isEmpty { OneNote("Nothing yet.") }
                ForEach(done) { item in
                    OneRow(item.title, lead: { OneDayLead(item: item) }, trail: { check(item, data) })
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
    }

    /// Only what you ticked can be taken back; a ride or meeting that's over just is.
    @ViewBuilder
    private func check(_ item: OneThing.Item, _ data: OneData) -> some View {
        if canTakeBack(item, data) {
            Button { takeBack(item, data) } label: {
                OneCheck(on: true).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Take back " + item.title)
        }
    }

    private func canTakeBack(_ item: OneThing.Item, _ data: OneData) -> Bool {
        if data.isChecked(item.id, on: data.now) { return true }
        guard let slot = OneThing.mealSlot(of: item.id) else { return false }
        return !data.logged(slot, on: data.now).isEmpty
    }

    /// Takes off the check and, for a meal, what was logged with it. Undo puts both back.
    private func takeBack(_ item: OneThing.Item, _ data: OneData) {
        let key = DayKey.of(data.now)
        let id = item.id
        var logged: FoodEntry?
        if let slot = OneThing.mealSlot(of: id) {
            let had = data.logged(slot, on: data.now)
            logged = had.first { $0.name == item.title } ?? had.last
        }
        let copy = logged.map { copyOf($0) }
        let name = logged?.name ?? item.title
        let marks = data.checks.filter { $0.dayKey == key && $0.blockID == id }
        let hadMark = !marks.isEmpty
        for mark in marks { context.delete(mark) }
        if let logged { context.delete(logged) }
        toast = OneToast(logged == nil ? name + " is back on your day" : "Took back " + name) {
            if hadMark { context.insert(BlockCheck(dayKey: key, blockID: id)) }
            if let copy { context.insert(copy) }
        }
    }

    private func copyOf(_ entry: FoodEntry) -> FoodEntry {
        let copy = FoodEntry(date: entry.date, slot: entry.slot, name: entry.name, source: entry.source,
                             calories: entry.calories, protein: entry.protein, carbs: entry.carbs, fat: entry.fat)
        copy.restaurantID = entry.restaurantID
        copy.photo = entry.photo
        return copy
    }
}
#endif
