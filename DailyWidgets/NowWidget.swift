import WidgetKit
import SwiftUI
import ActivityKit
import AppIntents

// MARK: - Now widget (what you're doing and how much time is left)

struct NowEntry: TimelineEntry {
    let date: Date
    let state: NowPlan.State
    /// The next few things after the current one.
    let upcoming: [SharedStore.Item]
    /// A running or paused pomodoro (shown instead of the timeline item).
    var focus: Pomodoro.Active? = nil
    /// Which of the day's six slices it is, if the app has said.
    var slice: Int? = nil
}

struct NowProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowEntry {
        let now = Date()
        let work = SharedStore.Item(blockID: "work", dayKey: "", title: "Work", subtitle: "",
                                    start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(5400),
                                    symbol: "briefcase.fill", category: "work", done: false)
        let gym = SharedStore.Item(blockID: "gym", dayKey: "", title: "Gym", subtitle: "Push day",
                                   start: now.addingTimeInterval(7200), end: now.addingTimeInterval(11000),
                                   symbol: "dumbbell.fill", category: "gym", done: false)
        return NowEntry(date: now, state: NowPlan.State(current: work, next: gym), upcoming: [gym], slice: 1)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context)
                   : entry(at: Date(), items: SharedStore.currentItems(), focus: SharedStore.activeFocus,
                         slices: SharedStore.load().slices))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowEntry>) -> Void) {
        let now = Date()
        let items = SharedStore.currentItems()
        let focus = SharedStore.activeFocus
        let slices = SharedStore.load().slices
        // A new entry every time something starts or ends; the countdowns tick on their own in between.
        var changes = NowPlan.changeDates(after: now, items: items)
        if let focus, !focus.isPaused, focus.end > now { changes.append(focus.end) }
        changes += (slices ?? []).filter { $0 > now }
        let dates: [Date] = [now] + Set(changes).sorted().prefix(30)
        let entries = dates.map { entry(at: $0, items: items, focus: focus, slices: slices) }
        let policy: TimelineReloadPolicy = dates.count > 1 ? .atEnd : .after(now.addingTimeInterval(3600))
        completion(Timeline(entries: entries, policy: policy))
    }

    private func entry(at date: Date, items: [SharedStore.Item], focus: Pomodoro.Active?, slices: [Date]?) -> NowEntry {
        let state = NowPlan.state(at: date, items: items)
        let upcoming = items.filter { !$0.done && $0.start > date }.sorted { $0.start < $1.start }
        let liveFocus = focus.flatMap { $0.isPaused || $0.end > date ? $0 : nil }
        return NowEntry(date: date, state: state, upcoming: Array(upcoming.prefix(3)), focus: liveFocus,
                        slice: slice(at: date, slices))
    }

    /// How many of today's slices have passed. Nil when the app hasn't written any for this day.
    private func slice(at date: Date, _ slices: [Date]?) -> Int? {
        let today = (slices ?? []).filter { Calendar.current.isDate($0, inSameDayAs: date) }
        return today.isEmpty ? nil : min(today.filter { $0 <= date }.count, 5)
    }
}

struct NowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            rectangular.containerBackground(.clear, for: .widget)
        case .accessoryCircular:
            circular.containerBackground(.clear, for: .widget)
        case .systemMedium:
            HStack(alignment: .top, spacing: 14) {
                main
                VStack(alignment: .leading, spacing: 9) {
                    Text("Then")
                        .font(.footnote.weight(.bold))
                        .opacity(0.8)
                    ForEach(laterItems.prefix(3), id: \.id) { item in laterRow(item) }
                    Spacer(minLength: 0)
                }
                .frame(width: 128, alignment: .leading)
            }
            .foregroundStyle(.white)
            .containerBackground(fill, for: .widget)
        default:
            main
                .foregroundStyle(.white)
                .containerBackground(fill, for: .widget)
        }
    }

    /// The color says what kind of moment it is; free time and focus are the quiet one.
    private var fill: Color {
        guard entry.focus == nil, let current = entry.state.current else { return Color.spotQuiet }
        return Color.spot(current.category)
    }

    /// Items for the "Then" column (skips the one already shown).
    private var laterItems: [SharedStore.Item] {
        entry.state.current == nil && !isFree ? Array(entry.upcoming.dropFirst()) : entry.upcoming
    }

    /// Nothing on, and the next thing is still today.
    private var isFree: Bool {
        guard entry.state.current == nil, let next = entry.state.next else { return false }
        return Calendar.current.isDate(next.start, inSameDayAs: entry.date)
    }

    private func laterRow(_ item: SharedStore.Item) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.symbol).font(.caption.weight(.semibold)).frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.caption.weight(.bold)).lineLimit(1)
                Text(item.start.formatted(date: .omitted, time: .shortened)).font(.caption2).opacity(0.8)
            }
        }
    }

    @ViewBuilder
    private var main: some View {
        if let focus = entry.focus {
            block(note: focusNote(focus), title: focus.phase == .focus && !focus.label.isEmpty ? focus.label : focus.phase.title,
                  symbol: focus.phase.symbol, showsWheel: false) {
                if let paused = focus.pausedRemaining {
                    Text(Pomodoro.clock(paused))
                } else {
                    Text(timerInterval: focus.virtualStart...focus.end, countsDown: true)
                }
            }
        } else if let current = entry.state.current {
            let end = NowPlan.end(of: current)
            block(note: "Until " + end.formatted(date: .omitted, time: .shortened), title: current.name,
                  symbol: current.symbol, showsWheel: true) {
                Text(timerInterval: current.start...end, countsDown: true)
            }
        } else if let next = entry.state.next {
            if isFree {
                block(note: "Until " + next.start.formatted(date: .omitted, time: .shortened), title: "Free",
                      symbol: "sun.max.fill", showsWheel: true) {
                    Text(timerInterval: entry.date...next.start, countsDown: true)
                }
            } else {
                block(note: "Next, " + next.start.formatted(.dateTime.weekday(.wide)), title: next.name,
                      symbol: next.symbol, showsWheel: false) {
                    Text(next.start.formatted(date: .omitted, time: .shortened))
                }
            }
        } else {
            block(note: "Open Daily to plan", title: "Nothing coming up", symbol: "sun.max.fill", showsWheel: false) {
                EmptyView()
            }
        }
    }

    private func focusNote(_ focus: Pomodoro.Active) -> String {
        if focus.isPaused { return "Paused" }
        return focus.phase == .focus ? "Round \(focus.round)" : "Break"
    }

    /// The day's wheel (or a symbol) on top, then when, what and the big number.
    private func block<Number: View>(note: String, title: String, symbol: String, showsWheel: Bool,
                                     @ViewBuilder number: () -> Number) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsWheel, let slice = entry.slice {
                WidgetWheel(now: slice).frame(width: 48, height: 48)
            } else {
                Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).frame(height: 40)
            }
            Spacer(minLength: 0)
            Text(note).font(.footnote).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8)
            Text(title).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            number()
                .font(.system(size: 28, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var rectangular: some View {
        if let current = entry.state.current {
            let end = NowPlan.end(of: current)
            VStack(alignment: .leading, spacing: 2) {
                Label(current.name, systemImage: current.symbol)
                    .font(.headline)
                    .lineLimit(1)
                    .widgetAccentable()
                ProgressView(timerInterval: current.start...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                Text("\(Text(timerInterval: current.start...end, countsDown: true)) left")
                    .font(.caption)
                    .monospacedDigit()
            }
        } else if let next = entry.state.next {
            VStack(alignment: .leading, spacing: 2) {
                Text("Next").font(.caption)
                Label(next.name, systemImage: next.symbol)
                    .font(.headline)
                    .lineLimit(1)
                    .widgetAccentable()
                Text(next.start.formatted(date: .omitted, time: .shortened)).font(.caption)
            }
        } else {
            Text("Nothing coming up")
        }
    }

    @ViewBuilder
    private var circular: some View {
        if let current = entry.state.current {
            ProgressView(timerInterval: current.start...NowPlan.end(of: current), countsDown: true) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: current.symbol)
            }
            .progressViewStyle(.circular)
            .widgetAccentable()
        } else if let next = entry.state.next {
            VStack(spacing: 0) {
                Image(systemName: next.symbol)
                Text(next.start.formatted(.dateTime.hour().minute()))
                    .font(.system(size: 10, weight: .semibold))
                    .minimumScaleFactor(0.6)
            }
        } else {
            Image(systemName: "checkmark")
        }
    }
}

struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Now", provider: NowProvider()) { entry in
            NowWidgetView(entry: entry)
        }
        .configurationDisplayName("Now")
        .description("What you're doing right now and how much time is left.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

// MARK: - Next widget (the next meal, workout or event, in its color)

struct NextThingView: View {
    let entry: NowEntry

    /// Getting up and winding down aren't worth a widget.
    private var item: SharedStore.Item? { entry.upcoming.first { $0.category != "sleep" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Spacer(minLength: 0)
            if let item {
                Text(note(item)).font(.footnote).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8)
                Text(item.name).font(.title3.weight(.bold)).lineLimit(2).minimumScaleFactor(0.7)
            } else {
                Text("Nothing coming up").font(.title3.weight(.bold))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .overlay(alignment: .topTrailing) { picture }
        .containerBackground(item.map { Color.spot($0.category) } ?? Color.spotQuiet, for: .widget)
    }

    @ViewBuilder
    private var picture: some View {
        if let art = item?.art {
            Image(art).resizable().scaledToFit().frame(width: 74, height: 74).offset(x: 8, y: -8).accessibilityHidden(true)
        } else {
            Image(systemName: item?.symbol ?? "sun.max.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
        }
    }

    private func note(_ item: SharedStore.Item) -> String {
        let time = item.start.formatted(date: .omitted, time: .shortened)
        if item.daysAhead(from: entry.date) == 0 { return "Next, " + time }
        return item.start.formatted(.dateTime.weekday(.abbreviated)) + ", " + time
    }
}

struct NextThingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextThing", provider: NowProvider()) { entry in
            NextThingView(entry: entry)
        }
        .configurationDisplayName("Next")
        .description("The next meal, workout or event.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - The day's wheel

/// The day as Daily's icon: the white slice is now, brighter ones are done, faint ones are still to come.
/// The same drawing as `DaySlices` in the app.
struct WidgetWheel: View {
    /// 0...5.
    let now: Int

    var body: some View {
        ZStack {
            ForEach(0..<6, id: \.self) { index in
                if index == now {
                    WidgetWedge(turns: index - 1, raised: true).fill(Color.white)
                } else {
                    WidgetWedge(turns: index - 2).fill(Color.white.opacity(index < now ? 0.55 : 0.25))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct WidgetWedge: Shape {
    var turns: Int
    var raised = false

    /// Drawn in the icon's 1024-point space; the wheel sits in the middle 860 points.
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if raised {
            p.move(to: CGPoint(x: 584.3, y: 447.5))
            p.addLine(to: CGPoint(x: 727.4, y: 204.6))
            p.addQuadCurve(to: CGPoint(x: 794.0, y: 189.7), control: CGPoint(x: 752.8, y: 161.5))
            p.addRelativeArc(center: CGPoint(x: 564.02, y: 482.09), radius: 372,
                             startAngle: .degrees(-51.81), delta: .degrees(43.59))
            p.addQuadCurve(to: CGPoint(x: 885.9, y: 479.2), control: CGPoint(x: 935.9, y: 478.8))
            p.addLine(to: CGPoint(x: 604.0, y: 481.7))
            p.addQuadCurve(to: CGPoint(x: 584.3, y: 447.5), control: CGPoint(x: 564.0, y: 482.0))
        } else {
            p.move(to: CGPoint(x: 578.2, y: 530.0))
            p.addLine(to: CGPoint(x: 825.3, y: 536.4))
            p.addQuadCurve(to: CGPoint(x: 866.9, y: 583.4), control: CGPoint(x: 871.3, y: 537.6))
            p.addRelativeArc(center: CGPoint(x: 541.41, y: 529.05), radius: 330,
                             startAngle: .degrees(9.48), delta: .degrees(41.02))
            p.addQuadCurve(to: CGPoint(x: 689.8, y: 771.1), control: CGPoint(x: 713.9, y: 810.4))
            p.addLine(to: CGPoint(x: 560.7, y: 560.4))
            p.addQuadCurve(to: CGPoint(x: 578.2, y: 530.0), control: CGPoint(x: 541.4, y: 529.0))
        }
        p.closeSubpath()
        let scale = min(rect.width, rect.height) / 860
        let fit = CGAffineTransform(translationX: -512, y: -512)
            .concatenating(CGAffineTransform(rotationAngle: CGFloat(turns) * .pi / 3))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY))
        return p.applying(fit)
    }
}

// MARK: - Now Live Activity (Lock Screen + Dynamic Island)

extension NowContentState {
    /// When to walk out the door, for the ride that's coming up. The app keeps it with the departures.
    var leaveBy: Date? {
        guard gym == nil, isUpcoming, category == "commute" else { return nil }
        let ride = SharedStore.load().departures.first { $0.title == title && abs($0.start.timeIntervalSince(end)) < 1 }
        return ride.map { max($0.leaveBy, start) }
    }

    /// What the card counts down to.
    var countsTo: Date { leaveBy ?? end }

    /// "Starts at 6:52 PM", "Until 5:00 PM", "Leave by 6:40 PM".
    var when: String {
        if let leaveBy { return "Leave by " + leaveBy.formatted(date: .omitted, time: .shortened) }
        return (isUpcoming ? "Starts at " : "Until ") + end.formatted(date: .omitted, time: .shortened)
    }
}

/// Time left on the card; a fixed value while a pomodoro is paused.
struct NowTimerText: View {
    let state: NowAttributes.ContentState

    var body: some View {
        if let paused = state.pausedRemaining {
            Text(Pomodoro.clock(paused))
        } else {
            Text(timerInterval: state.start...state.countsTo, countsDown: true)
        }
    }
}

struct NowProgressBar: View {
    let state: NowAttributes.ContentState

    var body: some View {
        if let paused = state.pausedRemaining {
            let total = max(state.end.timeIntervalSince(state.start), 1)
            ProgressView(value: min(max(1 - paused / total, 0), 1))
        } else {
            ProgressView(timerInterval: state.start...state.countsTo, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
        }
    }
}

/// The first line of a card: what it is, and a time on the right.
struct CardTop: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(minWidth: 24)
            Text(title).font(.headline).lineLimit(1)
            Spacer(minLength: 8)
            Text(detail).font(.subheadline).opacity(0.9).lineLimit(1).layoutPriority(1)
        }
    }
}

/// The small label over the big number.
struct CardNumber<Number: View>: View {
    let label: String
    @ViewBuilder let number: () -> Number

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.footnote).opacity(0.85)
            number()
                .font(.system(size: 34, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The white button on a card.
struct CardPill<I: AppIntent>: View {
    let title: String
    var isMain = true
    let intent: I

    var body: some View {
        Button(intent: intent) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .foregroundStyle(isMain ? Color.widgetInk : Color.white)
                .padding(.horizontal, isMain ? 18 : 14)
                .frame(height: 42)
                .background(isMain ? Color.white : Color.white.opacity(0.2), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

struct NowLockScreenView: View {
    let state: NowAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let card = state.gym {
                GymLockScreenView(card: card, state: state, isStale: isStale)
            } else if isStale {
                staleView
            } else {
                CardTop(symbol: state.symbol, title: state.title, detail: detail)
                HStack(alignment: .bottom, spacing: 10) {
                    CardNumber(label: label) { NowTimerText(state: state) }
                    button
                }
                NowProgressBar(state: state).tint(.white)
                if !state.isUpcoming, let next = state.nextTitle, let at = state.nextStart {
                    Text("Then \(next) at \(at.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .opacity(0.85)
                        .lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }

    /// The ride's own time on the right; everything else says when it ends or starts.
    private var detail: String {
        state.leaveBy == nil ? state.when : state.end.formatted(date: .omitted, time: .shortened)
    }

    private var label: String {
        if state.pausedRemaining != nil { return "Paused" }
        if let leaveBy = state.leaveBy { return leaveBy > Date() ? "Leave in" : "Time to go" }
        return state.isUpcoming ? "Starts in" : "Time left"
    }

    @ViewBuilder
    private var button: some View {
        if state.leaveBy != nil {
            CardPill(title: "See the trip", intent: SeeTripIntent())
        } else if !state.isUpcoming {
            if state.itemID == NowActivity.restItemID {
                CardPill(title: "I’m ready", intent: NowDoneIntent(itemID: state.itemID))
            } else if state.itemID == NowActivity.focusItemID {
                CardPill(title: "Stop", intent: NowDoneIntent(itemID: state.itemID))
            } else {
                CardPill(title: "Done", intent: NowDoneIntent(itemID: state.itemID))
            }
        }
    }

    /// Shown once the block's time is up and the app hasn't updated the card yet.
    @ViewBuilder
    private var staleView: some View {
        if !state.isUpcoming, let next = state.nextTitle, let at = state.nextStart {
            CardTop(symbol: state.nextSymbol ?? "arrow.right", title: next, detail: at.formatted(date: .omitted, time: .shortened))
            staleRow("Next")
        } else {
            CardTop(symbol: state.symbol, title: state.title, detail: state.end.formatted(date: .omitted, time: .shortened))
            staleRow(state.isUpcoming ? (state.category == "commute" ? "Leaving now" : "Starting now") : "Time’s up")
        }
    }

    private func staleRow(_ text: String) -> some View {
        HStack {
            Text(text).font(.title3.weight(.bold))
            Spacer(minLength: 8)
            CardPill(title: "Update", intent: NowRefreshIntent())
        }
    }
}

/// The Dynamic Island's parts. A workout has its own (`GymLiveViews`).
private struct IslandIcon: View {
    let state: NowAttributes.ContentState

    var body: some View {
        if let card = state.gym {
            GymGear(card: card, size: 40)
        } else {
            Image(systemName: state.symbol)
                .font(.title2)
                .foregroundStyle(Color.category(state.category))
        }
    }
}

private struct IslandTitle: View {
    let state: NowAttributes.ContentState
    let isStale: Bool

    private var title: String { state.gym?.title(isStale: isStale) ?? state.title }
    private var subtitle: String {
        if let card = state.gym { return card.subtitle(isStale: isStale) }
        return state.when
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.headline).lineLimit(1)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

private struct IslandNumber: View {
    let state: NowAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Group {
            if let card = state.gym {
                GymFigure(card: card, state: state, isStale: isStale)
            } else {
                NowTimerText(state: state)
            }
        }
        .font(.title3.weight(.heavy).monospacedDigit())
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 90, alignment: .trailing)
    }
}

private struct IslandBottom: View {
    let state: NowAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if let card = state.gym {
            GymControls(card: card, state: state, isStale: isStale)
        } else if !state.isUpcoming {
            VStack(alignment: .leading, spacing: 6) {
                NowProgressBar(state: state)
                    .tint(Color.category(state.category))
                if let next = state.nextTitle, let at = state.nextStart {
                    Text("Then \(next) at \(at.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

private struct IslandCompactIcon: View {
    let state: NowAttributes.ContentState

    var body: some View {
        if let card = state.gym {
            GymGear(card: card, size: 24)
        } else {
            Image(systemName: state.symbol).foregroundStyle(Color.category(state.category))
        }
    }
}

private struct IslandCompactNumber: View {
    let state: NowAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Group {
            if let card = state.gym {
                GymFigure(card: card, state: state, isStale: isStale, isCompact: true)
                    .frame(maxWidth: 64)
            } else {
                NowTimerText(state: state)
                    .frame(maxWidth: 56)
            }
        }
        .monospacedDigit()
        .foregroundStyle(Color.category(state.category))
    }
}

struct NowLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NowAttributes.self) { context in
            NowLockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color.spot(context.state.gym == nil ? context.state.category : "gym"))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let isStale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    IslandIcon(state: state).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    IslandTitle(state: state, isStale: isStale)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandNumber(state: state, isStale: isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandBottom(state: state, isStale: isStale)
                }
            } compactLeading: {
                IslandCompactIcon(state: state)
            } compactTrailing: {
                IslandCompactNumber(state: state, isStale: isStale)
            } minimal: {
                Image(systemName: state.symbol).foregroundStyle(Color.category(state.category))
            }
        }
    }
}
