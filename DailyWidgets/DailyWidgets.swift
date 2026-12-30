import WidgetKit
import SwiftUI
import UIKit
import ActivityKit
import AppIntents

// Widget colors mirror Palette in the app (the widget is a separate target).
extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    /// A color that switches between two hex values for light and dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }

    // The One thing look: one color fills a widget and says what kind of moment it is (`Palette.spot…`).
    static let spotFood = Color(light: 0x1D6540, dark: 0x123B26)
    static let spotGym = Color(light: 0xB84A18, dark: 0x5F2A11)
    static let spotRide = Color(light: 0x1D4FA8, dark: 0x16305F)
    static let spotQuiet = Color(light: 0x2B3350, dark: 0x171C30)
    static let spotEvent = Color(light: 0xA02C60, dark: 0x561A35)
    /// Text on a white button.
    static let widgetInk = Color(hex: 0x15171C)

    /// The fill for a timeline category.
    static func spot(_ category: String) -> Color {
        switch category {
        case "commute": return spotRide
        case "gym": return spotGym
        case "food": return spotFood
        case "general": return spotEvent
        default: return spotQuiet
        }
    }

    static let dailyTeal = Color(light: 0x157A97, dark: 0x5BC0DE)
}

@main
struct DailyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NowWidget()
        NextThingWidget()
        TimelineWidget()
        NextUpWidget()
        WaterWidget()
        DepartureLiveActivity()
        NowLiveActivity()
    }
}

// MARK: - Timeline (your next few blocks, with check-offs)

struct TimelineWidgetEntry: TimelineEntry {
    let date: Date
    let items: [SharedStore.Item]
}

struct TimelineWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimelineWidgetEntry {
        let now = Date()
        let sample = [
            SharedStore.Item(blockID: "out", dayKey: "", title: "Shuttle to work", subtitle: "Leave by 7:35 AM",
                             start: now.addingTimeInterval(1800), end: nil, symbol: "bus.fill", category: "commute", done: false),
            SharedStore.Item(blockID: "lunch", dayKey: "", title: "Lunch", subtitle: "Planned: Turkey chili",
                             start: now.addingTimeInterval(16000), end: nil, symbol: "fork.knife", category: "food", done: false)
        ]
        return TimelineWidgetEntry(date: now, items: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TimelineWidgetEntry) -> Void) {
        completion(entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimelineWidgetEntry>) -> Void) {
        let now = Date()
        let items = SharedStore.load().items ?? []
        // Move on as each item finishes.
        var dates = [now]
        dates += items.map { $0.end ?? $0.start.addingTimeInterval(30 * 60) }.filter { $0 > now }
        let entries = dates.prefix(15).map { entry(at: $0) }
        let refresh = Calendar.current.date(byAdding: .hour, value: 3, to: now) ?? now.addingTimeInterval(10800)
        completion(Timeline(entries: Array(entries), policy: .after(refresh)))
    }

    private func entry(at date: Date) -> TimelineWidgetEntry {
        let items = SharedStore.currentItems().filter { NowPlan.end(of: $0) > date }
        return TimelineWidgetEntry(date: date, items: items)
    }
}

extension Color {
    /// Category colors on black, for the Dynamic Island (dark-mode Palette values).
    static func category(_ category: String) -> Color {
        switch category {
        case "commute": return Color(hex: 0x4C8DF0)
        case "gym": return Color(hex: 0xEE7A45)
        case "food": return Color(hex: 0x3FAE74)
        case "sleep": return Color(hex: 0x8C8CF0)
        case "work": return Color(hex: 0x9AA0AB)
        case "focus": return Color(hex: 0xF26B5B)
        case "break": return Color(hex: 0x5BC0DE)
        default: return Color(hex: 0xF07AA8)
        }
    }
}

extension SharedStore.Item {
    /// "Working", the planned dish, or the title.
    var name: String { dish ?? (blockID == "work" && title == "Work" ? "Working" : title) }

    /// How many days after the entry date this item is (for the "+1" mark).
    func daysAhead(from date: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: start)).day ?? 0
    }
}

struct TimelineWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TimelineWidgetEntry

    private var rowCount: Int { family == .systemLarge ? 5 : 2 }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if entry.items.isEmpty {
                Text("Nothing coming up")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(entry.items.prefix(rowCount).enumerated()), id: \.element.id) { index, item in
                        row(item, isLast: index == min(rowCount, entry.items.count) - 1)
                    }
                    Spacer(minLength: 0)
                }
            }
            Button(intent: AddEventIntent()) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.widgetInk)
                    .frame(width: 44, height: 44)
                    .background(Color.white, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add")
        }
        .containerBackground(Color.spotQuiet, for: .widget)
    }

    private func row(_ item: SharedStore.Item, isLast: Bool) -> some View {
        let ahead = item.daysAhead(from: entry.date)
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                if !isLast {
                    Rectangle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 4)
                        .frame(maxHeight: .infinity)
                        .offset(y: 26)
                }
                Circle()
                    .fill(item.done ? Color.white : Color.white.opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: item.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(item.done ? Color.widgetInk : Color.white)
            }
            .frame(width: 44)

            VStack(alignment: .leading, spacing: 1) {
                (Text(item.start.formatted(date: .omitted, time: .shortened))
                 + Text(ahead > 0 ? "+\(ahead)" : "").font(.caption2).baselineOffset(5))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(item.done ? Color.white.opacity(0.6) : Color.white)
                    .strikethrough(item.done)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(intent: ToggleBlockIntent(itemID: item.id)) {
                ZStack {
                    Circle()
                        .strokeBorder(Color.white.opacity(item.done ? 1 : 0.6), lineWidth: 2)
                        .background(Circle().fill(item.done ? Color.white : Color.clear))
                    if item.done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(Color.widgetInk)
                    }
                }
                .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.done ? "Not done: " + item.name : "Done: " + item.name)
            .padding(.trailing, isLast ? 52 : 0)
        }
        .frame(maxHeight: family == .systemLarge ? 60 : 56)
    }
}

struct TimelineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Timeline", provider: TimelineWidgetProvider()) { entry in
            TimelineWidgetView(entry: entry)
        }
        .configurationDisplayName("Timeline")
        .description("Your next few things across today and tomorrow. Tap a circle to check it off.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Next up

struct NextUpEntry: TimelineEntry {
    let date: Date
    let next: SharedStore.Departure?
    let after: SharedStore.Departure?
    let snapshot: SharedStore.Snapshot
}

struct NextUpProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextUpEntry {
        let sample = SharedStore.Departure(title: "Shuttle to work", subtitle: "Leave by 7:35 AM",
                                           start: Date().addingTimeInterval(1800), leaveBy: Date().addingTimeInterval(1200),
                                           isEstimate: false, symbol: "bus.fill",
                                           arrives: Date().addingTimeInterval(3600), goesHome: false)
        return NextUpEntry(date: Date(), next: sample, after: nil, snapshot: SharedStore.Snapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (NextUpEntry) -> Void) {
        completion(entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextUpEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedStore.load()
        // A new entry when the countdown starts, when it's time to go and when a ride has left.
        var changes: [Date] = []
        for ride in snapshot.departures {
            changes += [ride.leaveBy.addingTimeInterval(-NextUpView.countdown), ride.leaveBy, ride.start.addingTimeInterval(60)]
        }
        let dates: [Date] = [now] + changes.filter { $0 > now }.sorted()
        let entries = dates.prefix(16).map { entry(at: $0, snapshot: snapshot) }
        let refresh = Calendar.current.date(byAdding: .hour, value: 2, to: now) ?? now.addingTimeInterval(7200)
        completion(Timeline(entries: Array(entries), policy: .after(refresh)))
    }

    private func entry(at date: Date, snapshot: SharedStore.Snapshot = SharedStore.load()) -> NextUpEntry {
        let upcoming = snapshot.departures.filter { $0.start > date }.sorted { $0.start < $1.start }
        return NextUpEntry(date: date, next: upcoming.first, after: upcoming.dropFirst().first, snapshot: snapshot)
    }
}

struct NextUpView: View {
    /// The last hour counts down; before that it says the time.
    static let countdown: TimeInterval = 3600

    @Environment(\.widgetFamily) private var family
    let entry: NextUpEntry

    var body: some View {
        accessoryOrMain
    }

    @ViewBuilder
    private var accessoryOrMain: some View {
        switch family {
        case .accessoryInline, .accessoryRectangular:
            accessory
                .containerBackground(.clear, for: .widget)
        default:
            mainView
        }
    }

    @ViewBuilder
    private var accessory: some View {
        switch family {
        case .accessoryInline:
            if let next = entry.next {
                Text("\(next.title) \(next.start.formatted(date: .omitted, time: .shortened))")
            } else {
                Text("No rides")
            }
        case .accessoryRectangular:
            if let next = entry.next {
                VStack(alignment: .leading, spacing: 1) {
                    Text(next.title).font(.headline).widgetAccentable()
                    Text((next.isEstimate ? "About " : "") + next.start.formatted(date: .omitted, time: .shortened))
                    Text("Leave by \(next.leaveBy.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                }
            } else {
                Text("No rides coming up")
            }
        default:
            EmptyView()
        }
    }

    private var mainView: some View {
        Group {
            if let next = entry.next {
                if family == .systemMedium { wide(next) } else { small(next) }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Image(systemName: "tram.fill").font(.system(size: 24, weight: .semibold))
                    Spacer(minLength: 0)
                    Text("No rides coming up").font(.title3.weight(.bold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .foregroundStyle(.white)
        .containerBackground(Color.spotRide, for: .widget)
    }

    private func wide(_ next: SharedStore.Departure) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: next.symbol).font(.system(size: 20, weight: .semibold))
                Text(next.title).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip(next)).font(.subheadline).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8)
                    if let after = entry.after {
                        Text("Then " + after.title + " at " + time(after.start)).font(.caption).opacity(0.75).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                leave(next, size: 32).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func small(_ next: SharedStore.Departure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: next.symbol).font(.system(size: 22, weight: .semibold))
            Text(next.title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Text(trip(next)).font(.caption).opacity(0.9).lineLimit(2)
            Spacer(minLength: 0)
            leave(next, size: 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func leave(_ next: SharedStore.Departure, size: CGFloat) -> some View {
        let left = next.leaveBy.timeIntervalSince(entry.date)
        return VStack(alignment: .leading, spacing: 0) {
            Text(left <= 0 ? "Time to go" : (left <= Self.countdown ? "Leave in" : "Leave by")).font(.footnote).opacity(0.9)
            Group {
                if left <= 0 {
                    Text("Now")
                } else if left <= Self.countdown {
                    Text(timerInterval: entry.date...next.leaveBy, countsDown: true)
                } else {
                    Text(time(next.leaveBy))
                }
            }
            .font(.system(size: size, weight: .bold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }

    /// "6:52 PM, home by 7:25 PM", with the day in front when it isn't today.
    private func trip(_ next: SharedStore.Departure) -> String {
        var text = (next.isEstimate ? "About " : "") + time(next.start)
        if !Calendar.current.isDate(next.start, inSameDayAs: entry.date) {
            text = next.start.formatted(.dateTime.weekday(.abbreviated)) + ", " + text
        }
        guard let arrives = next.arrives else { return text }
        return text + (next.goesHome == true ? ", home by " : ", there by ") + time(arrives)
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

struct NextUpWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextUp", provider: NextUpProvider()) { entry in
            NextUpView(entry: entry)
        }
        .configurationDisplayName("Next ride")
        .description("When to leave, and when you get there.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Water

struct WaterEntry: TimelineEntry {
    let date: Date
    let ounces: Int
    let goal: Int
}

struct WaterProvider: TimelineProvider {
    func placeholder(in context: Context) -> WaterEntry { WaterEntry(date: Date(), ounces: 48, goal: 100) }

    func getSnapshot(in context: Context, completion: @escaping (WaterEntry) -> Void) {
        completion(current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WaterEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: Date().addingTimeInterval(86400))
        completion(Timeline(entries: [current()], policy: .after(midnight)))
    }

    private func current() -> WaterEntry {
        WaterEntry(date: Date(), ounces: SharedStore.widgetWaterToday(), goal: max(SharedStore.load().waterGoal, 1))
    }
}

struct WaterWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WaterEntry

    var body: some View {
        if family == .accessoryCircular {
            Gauge(value: Double(min(entry.ounces, entry.goal)), in: 0...Double(entry.goal)) {
                Image(systemName: "drop.fill")
            } currentValueLabel: {
                Text("\(entry.ounces)")
            }
            .gaugeStyle(.accessoryCircular)
            .containerBackground(.clear, for: .widget)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Water")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.dailyTeal)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(entry.ounces)").font(.system(size: 30, weight: .heavy))
                    Text("of \(entry.goal) oz").font(.caption).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(min(entry.ounces, entry.goal)), total: Double(entry.goal))
                    .tint(Color.dailyTeal)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button(intent: AddWaterIntent(ounces: 8)) {
                        Text("+8").font(.subheadline.weight(.heavy)).frame(maxWidth: .infinity)
                    }
                    Button(intent: AddWaterIntent(ounces: 16)) {
                        Text("+16").font(.subheadline.weight(.heavy)).frame(maxWidth: .infinity)
                    }
                }
                .tint(Color.dailyTeal)
            }
            .containerBackground(.background, for: .widget)
        }
    }
}

struct WaterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Water", provider: WaterProvider()) { entry in
            WaterWidgetView(entry: entry)
        }
        .configurationDisplayName("Water")
        .description("Today’s water, with +8 and +16 oz buttons.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

// MARK: - Live Activity

struct DepartureLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DepartureAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                CardTop(symbol: context.state.symbol, title: context.state.title,
                        detail: context.state.departure.formatted(date: .omitted, time: .shortened))
                HStack(alignment: .bottom, spacing: 10) {
                    CardNumber(label: "Leave in") {
                        Text(timerInterval: Date()...max(Date(), context.state.leaveBy), countsDown: true)
                    }
                    CardPill(title: "See the trip", intent: SeeTripIntent())
                }
            }
            .foregroundStyle(.white)
            .padding(16)
            .activityBackgroundTint(Color.spotRide)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.title, systemImage: context.state.symbol)
                        .font(.subheadline.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date()...max(Date(), context.state.leaveBy), countsDown: true)
                        .font(.title3.weight(.heavy).monospacedDigit())
                        .frame(width: 80)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Leave by " + context.state.leaveBy.formatted(date: .omitted, time: .shortened)
                         + ", departs " + context.state.departure.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).foregroundStyle(Color.category("commute"))
            } compactTrailing: {
                Text(timerInterval: Date()...max(Date(), context.state.leaveBy), countsDown: true)
                    .monospacedDigit()
                    .frame(width: 44)
            } minimal: {
                Image(systemName: context.state.symbol).foregroundStyle(Color.category("commute"))
            }
        }
    }
}
