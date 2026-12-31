#if os(iOS)
import SwiftUI
import SwiftData

/// "Where does it go?": the day with its open spots. Tapping one puts something there.
struct OneAddToDaySheet: View {
    let day: Date
    /// Told what was added, for the message on the page behind.
    var onAdded: (OneToast) -> Void
    /// Called before the sheet closes when you pick Focus. Nil hides it.
    var onFocus: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var picked: Date?
    @State private var newEvent: OneNewEventDraft?
    @State private var added = false
    @State private var swapping: MealSlot?
    @State private var logDraft: LogDraft?
    @State private var draftAfterSwap: LogDraft?

    init(day: Date, onAdded: @escaping (OneToast) -> Void, onFocus: (() -> Void)? = nil) {
        self.day = day
        self.onAdded = onAdded
        self.onFocus = onFocus
    }

    private var isToday: Bool { Calendar.current.isDateInToday(day) }
    private var weekday: String { day.formatted(.dateTime.weekday(.wide)) }

    var body: some View {
        OneScope { data in content(data) }
            .background(Palette.bg.ignoresSafeArea())
            .presentationDragIndicator(.visible)
            .sheet(item: $newEvent, onDismiss: { if added { dismiss() } }) { draft in
                OneNewEventSheet(draft: draft) { toast in
                    added = true
                    onAdded(toast)
                }
            }
            .sheet(item: $swapping, onDismiss: {
                logDraft = draftAfterSwap
                draftAfterSwap = nil
            }) { slot in
                SwapMealSheet(slot: slot, day: day) { draftAfterSwap = LogDraft(slot: slot, source: .cooked) }
            }
            .sheet(item: $logDraft) { draft in LogMealSheet(draft: draft) }
    }

    private func content(_ data: OneData) -> some View {
        let from = isToday ? data.now : Calendar.current.startOfDay(for: day)
        let items = data.items(on: day)
        let entries = OneDayList.openSpots(items, from: from)
        let hasSpot = entries.contains { entry in
            if case .gap = entry { return true }
            return false
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                OneSheetHeader("Where does it go?",
                               detail: hasSpot ? "Tap an open spot in your \(weekday)." : "No open spots left in your \(weekday).")
                    .padding(.bottom, 4)
                ForEach(entries) { entry in
                    switch entry {
                    case .item(let item): bar(item)
                    case .gap(let gap): spot(gap)
                    }
                }
                others(items, from: from, data)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
    }

    // MARK: The day

    private func bar(_ item: OneThing.Item) -> some View {
        HStack(spacing: 10) {
            OneDayTime(date: item.start)
            Text(item.title)
                .font(.daily(size: 17, weight: .bold))
                .foregroundStyle(item.kind.listColor)
                .lineLimit(2)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(item.kind == .work || item.kind == .quiet ? Palette.card : item.kind.listTint,
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func spot(_ gap: OneDayList.Gap) -> some View {
        let on = picked == gap.start
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy) { picked = on ? nil : gap.start } } label: {
                HStack(spacing: 10) {
                    OneDayTime(date: gap.start)
                    HStack(spacing: 10) {
                        Image(systemName: "plus").font(.daily(size: 15, weight: .bold))
                        Text(OneDayList.spotName(gap.start)).font(.daily(size: 17, weight: .bold))
                        Spacer(minLength: 4)
                        Text(OneDayList.length(gap.minutes)).font(.daily(size: 14))
                    }
                    .foregroundStyle(on ? Palette.ink : Palette.muted)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .overlay {
                        shape.strokeBorder(on ? Palette.ink : Palette.idle, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    }
                    .contentShape(shape)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            if on { choices(gap) }
        }
    }

    private func choices(_ gap: OneDayList.Gap) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("Eat") { put("Snack", kind: .food, at: gap) }
                    .buttonStyle(SpotPillStyle(fill: Palette.foodTint, ink: Palette.foodText))
                Button("Move") { put("Walk", kind: .gym, at: gap) }
                    .buttonStyle(SpotPillStyle(fill: Palette.gymTint, ink: Palette.gymText))
                Button("Something else") {
                    newEvent = OneNewEventDraft(start: gap.start, minutes: min(gap.minutes, 60))
                }
                .buttonStyle(SpotPillStyle(fill: Palette.card, ink: Palette.ink))
            }
            .padding(.leading, OneDayTime.width + 10)
        }
    }

    /// Half an hour at the start of the spot.
    private func put(_ title: String, kind: EventKind, at gap: OneDayList.Gap) {
        let event = CustomEvent(title: title, start: gap.start, durationMinutes: 30, kind: kind, repeats: .none, remind: true)
        context.insert(event)
        let time = gap.start.formatted(date: .omitted, time: .shortened)
        onAdded(OneToast(title + " added at " + time) { if PantryMatch.isAlive(event) { context.delete(event) } })
        dismiss()
    }

    // MARK: Without a spot

    @ViewBuilder
    private func others(_ items: [OneThing.Item], from: Date, _ data: OneData) -> some View {
        let open = items.filter { $0.kind == .meal && !$0.done && OneThing.lapses($0) > from }
            .compactMap { OneThing.mealSlot(of: $0.id) }
            .filter { !data.isPlanned($0, on: day) }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(open) { slot in
                action(slot.title, detail: "Nothing planned yet", symbol: "fork.knife", kind: .meal) { swapping = slot }
                OneDivider()
            }
            if let onFocus {
                action("Focus", detail: "\(Pomodoro.Settings.load().focusMinutes) min on one thing", symbol: "timer", kind: .work) {
                    onFocus()
                    dismiss()
                }
                OneDivider()
            }
            action("New event", detail: "Any day, any time", symbol: "calendar", kind: .event) {
                newEvent = OneNewEventDraft(start: defaultStart(from), minutes: 60)
            }
        }
        .padding(.top, 8)
    }

    private func action(_ title: String, detail: String, symbol: String, kind: OneThing.Kind,
                        run: @escaping () -> Void) -> some View {
        Button(action: run) {
            OneRow(title, detail: detail,
                   lead: { OneIcon(symbol, color: kind.listColor, tint: kind == .work ? Palette.card : kind.listTint) },
                   trail: { Image(systemName: "plus").font(.daily(size: 17, weight: .semibold)).foregroundStyle(Palette.ink) })
        }
        .buttonStyle(.plain)
    }

    /// The next quarter of an hour today, or 6 in the evening on another day.
    private func defaultStart(_ from: Date) -> Date {
        isToday ? OneDayList.nextQuarter(from) : ClockTime(18, 0).on(day)
    }
}

// MARK: - New event

struct OneNewEventDraft: Identifiable {
    let id = UUID()
    var start: Date
    var minutes: Int
}

/// A name, a day and a time. "More options" opens the full editor with what's filled in.
struct OneNewEventSheet: View {
    let onSaved: (OneToast) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("remindersOn") private var remindersOn = false
    @State private var title = ""
    @State private var start: Date
    @State private var minutes: Int
    @State private var repeats: EventRepeat = .none
    @State private var remind = true
    @State private var showMore = false
    @State private var savedInEditor = false
    @FocusState private var titleFocused: Bool

    init(draft: OneNewEventDraft, onSaved: @escaping (OneToast) -> Void) {
        self.onSaved = onSaved
        _start = State(initialValue: draft.start)
        _minutes = State(initialValue: draft.minutes)
    }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var end: Binding<Date> {
        Binding(get: { start.addingTimeInterval(Double(minutes) * 60) },
                set: { minutes = OneDayList.minutes(from: start, to: $0) })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OneSheetHeader("New event")
                nameField
                times
                extras
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .onAppear { titleFocused = true }
        .sheet(isPresented: $showMore, onDismiss: { if savedInEditor { dismiss() } }) {
            EventEditor(event: nil, defaultDay: start,
                        imported: ImportedEvent(title: name, start: start, end: end.wrappedValue, link: "")) {
                savedInEditor = true
                onSaved(OneToast("Added to your day"))
            }
        }
    }

    private var nameField: some View {
        TextField("", text: $title, prompt: Text("What is it?").foregroundStyle(Palette.muted), axis: .vertical)
            .font(.daily(size: 21, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1...3)
            .focused($titleFocused)
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .accessibilityLabel("Name")
    }

    private var times: some View {
        OneCard {
            DatePicker(selection: $start, displayedComponents: .date) { label("Day") }.frame(minHeight: 58)
            OneDivider()
            DatePicker(selection: $start, displayedComponents: .hourAndMinute) { label("Starts") }.frame(minHeight: 58)
            OneDivider()
            DatePicker(selection: end, displayedComponents: .hourAndMinute) { label("Ends") }.frame(minHeight: 58)
            OneDivider()
            Menu {
                Picker("Repeats", selection: $repeats) {
                    ForEach(EventRepeat.allCases) { option in Text(option.title).tag(option) }
                }
            } label: {
                HStack {
                    label("Repeats")
                    Spacer(minLength: 8)
                    Text(repeats.title).font(.daily(size: 15)).foregroundStyle(Palette.muted)
                }
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
        }
        .tint(Palette.ink)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.daily(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
    }

    @ViewBuilder
    private var extras: some View {
        OneCard {
            OneSwitch("Remind me",
                      detail: remindersOn ? "\(MySchedule.reminderLeadMinutes) minutes before" : "Reminders are off in Settings",
                      isOn: $remind)
        }
        if CalendarSync.shared.isPushing { OneNote("It goes in your Daily calendar too.") }
    }

    private var buttons: some View {
        VStack(spacing: 2) {
            Button("Add") { save() }
                .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
                .disabled(name.isEmpty)
                .opacity(name.isEmpty ? 0.4 : 1)
            OneQuietButton("More options") { showMore = true }.foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .background(Palette.bg)
    }

    private func save() {
        guard !name.isEmpty else { return }
        let event = CustomEvent(title: name, start: start, durationMinutes: minutes, kind: .general, repeats: repeats, remind: remind)
        context.insert(event)
        let when = OneAdd.dayName(start, now: Date()) + " at " + start.formatted(date: .omitted, time: .shortened)
        onSaved(OneToast("\(name) added. \(when)") { if PantryMatch.isAlive(event) { context.delete(event) } })
        dismiss()
    }
}
#endif
