#if os(iOS)
import SwiftUI
import SwiftData

/// The month: photos, food and what you trained.
struct OneMonthPage: View {
    @Binding var zoom: OneZoom

    @Query(sort: \JournalEntry.date, order: .reverse) private var journal: [JournalEntry]
    /// Months from this one.
    @State private var offset = 0

    init(zoom: Binding<OneZoom>) {
        _zoom = zoom
    }

    var body: some View {
        OneScope { data in page(data) }
    }

    private func page(_ data: OneData) -> some View {
        let shown = month(offset, from: data.now)
        let grid = build(shown, data)
        let recap = OneMonth.recapMonth(viewing: shown, now: data.now)
        return OnePage("", spacing: 12) {
            pager(data.now)
            // A new month starts with its own selected day.
            OneMonthBoard(month: grid).id(grid.start)
            recapRow(recap)
        }
        .oneHeader(monthName(shown), subtitle: shown.formatted(.dateTime.year())) {
            OneZoomControl(zoom: $zoom)
        }
    }

    private func build(_ month: Date, _ data: OneData) -> OneMonth {
        let interval = Calendar.current.dateInterval(of: .month, for: month)
        let start = interval?.start ?? month
        let end = interval?.end ?? month
        let today = Calendar.current.startOfDay(for: data.now)
        let sessions = data.sessions.filter { $0.date >= start && $0.date < end }
        let cells: [Date?] = MonthGrid.cells(for: month)
        let ahead: [Date] = cells.compactMap { $0 }.filter { $0 >= today }
        return OneMonth.build(month: month, now: data.now, workouts: sessions.compactMap { OneWorkout($0) },
                              food: data.food, journal: journal, plans: data.plans,
                              training: OneMonth.trainingDays(in: ahead, planner: data.planner),
                              proteinGoal: MySchedule.proteinGoal)
    }

    // MARK: Moving between months

    private func month(_ offset: Int, from now: Date) -> Date {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .month, for: now)?.start ?? now
        return cal.date(byAdding: .month, value: offset, to: start) ?? start
    }

    private func monthName(_ date: Date) -> String { date.formatted(.dateTime.month(.wide)) }

    private func pager(_ now: Date) -> some View {
        OnePager(back: monthName(month(offset - 1, from: now)), forward: monthName(month(offset + 1, from: now)),
                 home: abs(offset) > 1 ? "This month" : nil,
                 canGoForward: offset < 12) { step in
            offset = step == 0 ? 0 : offset + step
        }
    }

    private func recapRow(_ month: Date) -> some View {
        NavigationLink {
            OneRecapPage(month: month)
        } label: {
            OneCard {
                OneRow("Your " + monthName(month)) { OneChevron() }
            }
        }
        .buttonStyle(.plain)
    }
}

/// The grid, what the marks mean, and the day you picked. Keeps the selection to itself, so tapping
/// a day doesn't work the month out again.
private struct OneMonthBoard: View {
    let month: OneMonth
    @State private var selected: Date

    init(month: OneMonth) {
        self.month = month
        _selected = State(initialValue: month.firstSelection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            weekdays
            grid
            legend
            if let day = month.days.first(where: { $0.date == selected }) { card(day) }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    }

    private var weekdays: some View {
        let symbols = MonthGrid.weekdaySymbols(calendar: OneWeeks.mondayFirst())
        return LazyVGrid(columns: columns, spacing: 0) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol).font(.daily(size: 13, weight: .bold)).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityHidden(true)
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(0..<month.blanks, id: \.self) { _ in
                Color.clear.frame(height: OneMonthCell.height)
            }
            ForEach(month.days) { day in
                Button { selected = day.date } label: {
                    OneMonthCell(day: day, isSelected: day.date == selected)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label(day))
                .accessibilityAddTraits(day.date == selected ? .isSelected : [])
            }
        }
    }

    private func label(_ day: OneMonth.Day) -> String {
        var parts: [String] = [day.date.formatted(.dateTime.weekday(.wide).month(.wide).day())]
        if day.when == .today { parts.append("today") }
        if day.trained { parts.append("trained") } else if day.training { parts.append("workout planned") }
        if day.hitProtein { parts.append("hit protein") }
        if day.photo != nil { parts.append("has a photo") }
        return parts.joined(separator: ", ")
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendItem("Trained", color: Palette.gym)
            legendItem("Hit protein", color: Palette.food)
        }
        .padding(.leading, 2)
        .accessibilityHidden(true)
    }

    private func legendItem(_ title: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 16, height: 7)
            Text(title).font(.daily(size: 14)).foregroundStyle(Palette.muted)
        }
    }

    // MARK: The day you picked

    private func card(_ day: OneMonth.Day) -> some View {
        NavigationLink {
            OneDayPage(day: day.date)
        } label: {
            HStack(spacing: 16) {
                picture(day)
                VStack(alignment: .leading, spacing: 3) {
                    Text(day.date.formatted(.dateTime.month(.wide).day()))
                        .font(.daily(size: 21, weight: .bold))
                        .foregroundStyle(Palette.ink)
                    if !day.summary.isEmpty {
                        Text(day.summary).font(.daily(size: 15)).foregroundStyle(Palette.ink)
                    }
                    if !day.caption.isEmpty {
                        Text("“" + day.caption + "”")
                            .font(.daily(size: 15))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                OneChevron()
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the day")
    }

    @ViewBuilder
    private func picture(_ day: OneMonth.Day) -> some View {
        if let photo = day.photo {
            PhotoThumbnail(data: photo, maxPixel: 300)
                .frame(width: 80, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .id(day.date)
                .accessibilityHidden(true)
        } else if let dish = day.dinner.dish {
            OneDish(name: dish, size: 80)
        }
    }
}

/// One day in the grid.
private struct OneMonthCell: View {
    static let height: CGFloat = 60

    let day: OneMonth.Day
    let isSelected: Bool

    init(day: OneMonth.Day, isSelected: Bool) {
        self.day = day
        self.isSelected = isSelected
    }

    private var isToday: Bool { day.when == .today }
    /// Days ahead stay plain: only what's planned.
    private var photo: Data? { day.when == .ahead ? nil : day.photo }
    private var dish: String? { day.when == .past && photo == nil ? day.dinner.dish : nil }
    private var hasPicture: Bool { photo != nil || dish != nil }

    private var fill: Color {
        if isToday { return Palette.ink }
        return day.when == .past ? Palette.card : Color.clear
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        fill
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .overlay { picture }
            .overlay(alignment: .top) { number.padding(.top, 6) }
            .overlay(alignment: .bottom) { marks.padding(.bottom, 6) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Palette.ink, lineWidth: isSelected ? 3 : 0) }
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var picture: some View {
        if let photo {
            PhotoThumbnail(data: photo, maxPixel: 200)
        } else if let dish {
            OneDish(name: dish, size: 52)
        }
    }

    private var numberColor: Color {
        if isToday { return Palette.bg }
        return day.when == .past ? Palette.ink : Palette.muted
    }

    /// On a picture the number sits on a small pill so it stays easy to read.
    private var number: some View {
        Text("\(day.number)")
            .font(.daily(size: 15, weight: .bold))
            .foregroundStyle(numberColor)
            .padding(.horizontal, 5)
            .background(hasPicture ? fill : Color.clear, in: Capsule())
    }

    private var marks: some View {
        HStack(spacing: 3) {
            if day.trained {
                mark(Palette.gym)
            } else if day.training {
                mark(Palette.gym.opacity(0.45))
            }
            if day.hitProtein { mark(Palette.food) }
        }
    }

    private func mark(_ color: Color) -> some View {
        Capsule().fill(color).frame(width: 14, height: 6)
    }
}
#endif
