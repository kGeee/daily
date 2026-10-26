import SwiftUI
import SwiftData

/// The days to draw for a month grid: `nil` for the blank cells before the 1st.
enum MonthGrid {
    static func cells(for month: Date, calendar cal: Calendar = .current) -> [Date?] {
        guard let interval = cal.dateInterval(of: .month, for: month),
              let length = cal.range(of: .day, in: .month, for: month)?.count else { return [] }
        let first = interval.start
        let weekday = cal.component(.weekday, from: first)
        let leading = (weekday - cal.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<length {
            cells.append(cal.date(byAdding: .day, value: offset, to: first))
        }
        return cells
    }

    /// Short weekday names in the calendar's order (S M T W T F S, or starting Monday).
    static func weekdaySymbols(calendar cal: Calendar = .current) -> [String] {
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let start = cal.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    /// Events on a day, earliest first.
    static func events(on day: Date, from events: [CustomEvent]) -> [CustomEvent] {
        let cal = Calendar.current
        func minutes(_ e: CustomEvent) -> Int {
            let parts = cal.dateComponents([.hour, .minute], from: e.start)
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        return events.filter { $0.occurs(on: day) }.sorted { minutes($0) < minutes($1) }
    }
}

/// Plan the month: see what's on each day and add things ahead of time.
struct MonthView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Query private var events: [CustomEvent]
    @Query private var overrides: [DayTypeOverride]
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern

    /// Set to jump Today to the chosen day.
    var openDay: ((Date) -> Void)? = nil

    @State private var month = Calendar.current.startOfDay(for: .now)
    @State private var selected = Calendar.current.startOfDay(for: .now)
    @State private var newEventDay: DayRef?
    @State private var editingEvent: CustomEvent?

    init(openDay: ((Date) -> Void)? = nil) {
        self.openDay = openDay
    }

    private var planner: DayPlanner { DayPlanner(pattern: pattern, overrides: overrides) }

    var body: some View {
        NavigationStack {
            content
                .background(Palette.bg.ignoresSafeArea())
                .toolbar {
                    // As a tab or in the Mac sidebar it's a page of its own, so there's nothing to close.
                    if isPresented {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
                }
        }
        .sheet(item: $newEventDay) { day in
            EventEditor(event: nil, defaultDay: day.date)
        }
        .sheet(item: $editingEvent) { event in
            EventEditor(event: event, defaultDay: selected)
        }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                monthHeader
                macGrid
            }
            ScrollView {
                dayCard
            }
            .frame(width: 300)
            .padding(.top, 8)
        }
        .padding(20)
        #else
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                monthHeader
                grid.card(padding: 12)
                dayCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        #endif
    }

    /// Mac: big day boxes with event names; click to select, double-click to add.
    private var macGrid: some View {
        let cells = MonthGrid.cells(for: month)
        let rows = Int((Double(cells.count) / 7).rounded(.up))
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Array(MonthGrid.weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 6)
                }
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<rows, id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { col in
                            let index = row * 7 + col
                            if index < cells.count, let day = cells[index] {
                                macDayCell(day)
                            } else {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Palette.card2.opacity(0.5))
                            }
                        }
                    }
                }
            }
        }
    }

    private func macDayCell(_ day: Date) -> some View {
        let cal = Calendar.current
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        let isToday = cal.isDateInToday(day)
        let dayEvents = MonthGrid.events(on: day, from: events)
        let type = planner.type(for: day)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(day.formatted(.dateTime.day()))
                    .font(.daily(size: 13, weight: .heavy))
                    .foregroundStyle(isToday ? Palette.onAccent : Palette.ink)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(isToday ? Palette.commute : Color.clear))
                Spacer(minLength: 0)
                if let type {
                    Capsule().fill(type.color.opacity(0.6)).frame(width: 14, height: 4)
                }
            }
            ForEach(Array(dayEvents.prefix(3).enumerated()), id: \.offset) { _, event in
                Text(event.title)
                    .font(.daily(size: 11, weight: .bold))
                    .foregroundStyle(Palette.onAccent)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(event.kind.category.color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            if dayEvents.count > 3 {
                Text("+\(dayEvents.count - 3) more")
                    .font(.daily(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.commute, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            selected = cal.startOfDay(for: day)
            newEventDay = DayRef(date: selected)
        }
        .onTapGesture {
            selected = cal.startOfDay(for: day)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var monthHeader: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(text: month.formatted(.dateTime.year()))
                Text(month.formatted(.dateTime.month(.wide)))
                    .font(.daily(size: 30, weight: .heavy))
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            circleButton("chevron.left") { shift(-1) }
                .accessibilityLabel("Previous month")
            circleButton("chevron.right") { shift(1) }
                .accessibilityLabel("Next month")
        }
        .padding(.top, 8)
    }

    private func circleButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.daily(.headline))
                .foregroundStyle(Palette.ink)
                .frame(width: 36, height: 36)
                .background(Palette.card, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        let cells = MonthGrid.cells(for: month)
        return VStack(spacing: 6) {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(MonthGrid.weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.daily(.caption2).weight(.bold))
                        .foregroundStyle(Palette.faint)
                }
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 52)
                    }
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let cal = Calendar.current
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        let isToday = cal.isDateInToday(day)
        let dayEvents = MonthGrid.events(on: day, from: events)
        let type = planner.type(for: day)
        return Button {
            selected = cal.startOfDay(for: day)
        } label: {
            VStack(spacing: 3) {
                Text(day.formatted(.dateTime.day()))
                    .font(.daily(size: 15, weight: isToday || isSelected ? .heavy : .semibold))
                    .foregroundStyle(isSelected ? Palette.onAccent : (isToday ? Palette.commuteText : Palette.ink))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(isSelected ? Palette.commute : Color.clear))
                HStack(spacing: 2) {
                    ForEach(Array(dayEvents.prefix(3).enumerated()), id: \.offset) { _, event in
                        Circle().fill(event.kind.category.color).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
                Capsule()
                    .fill(type?.color.opacity(0.55) ?? Color.clear)
                    .frame(width: 18, height: 3)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted)
                            + (dayEvents.isEmpty ? "" : ", \(dayEvents.count) events"))
    }

    private var dayCard: some View {
        let dayEvents = MonthGrid.events(on: selected, from: events)
        let type = planner.type(for: selected)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.daily(size: 20, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                    Text(type?.title ?? "Day off")
                        .font(.daily(.caption).weight(.semibold))
                        .foregroundStyle(type?.color ?? Palette.muted)
                }
                Spacer()
                if let openDay {
                    Button("Open day") {
                        openDay(selected)
                        dismiss()
                    }
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.commuteText)
                }
            }
            if dayEvents.isEmpty {
                Text("Nothing scheduled yet")
                    .font(.daily(.subheadline))
                    .foregroundStyle(Palette.muted)
            } else {
                ForEach(dayEvents) { event in
                    Button {
                        editingEvent = event
                    } label: {
                        eventRow(event)
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                newEventDay = DayRef(date: selected)
            } label: {
                Label("Add to " + selected.formatted(.dateTime.month(.abbreviated).day()), systemImage: "plus")
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Palette.commute, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    private func eventRow(_ event: CustomEvent) -> some View {
        let block = event.block(on: selected)
        return HStack(spacing: 12) {
            Image(systemName: event.kind.symbol)
                .font(.daily(size: 15, weight: .semibold))
                .foregroundStyle(event.kind.category.color)
                .frame(width: 36, height: 36)
                .background(Palette.circle, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(timeLabel(block) + (event.repeats == .none ? "" : " · " + event.repeats.title))
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.daily(.caption).weight(.bold))
                .foregroundStyle(Palette.faint)
        }
        .contentShape(Rectangle())
    }

    private func timeLabel(_ block: TimelineBlock) -> String {
        let start = block.start.formatted(date: .omitted, time: .shortened)
        guard let end = block.end else { return start }
        return start + " – " + end.formatted(date: .omitted, time: .shortened)
    }

    private func shift(_ months: Int) {
        let cal = Calendar.current
        guard let moved = cal.date(byAdding: .month, value: months, to: month) else { return }
        month = moved
        // Keep the selection inside the month you're looking at.
        if !cal.isDate(selected, equalTo: moved, toGranularity: .month) {
            selected = cal.isDate(moved, equalTo: .now, toGranularity: .month)
                ? cal.startOfDay(for: .now)
                : (cal.dateInterval(of: .month, for: moved)?.start ?? moved)
        }
    }
}

/// A day to open the event editor on (sheet(item:) needs something Identifiable).
struct DayRef: Identifiable {
    let date: Date
    var id: TimeInterval { date.timeIntervalSinceReferenceDate }
}
