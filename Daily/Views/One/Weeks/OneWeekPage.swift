#if os(iOS)
import SwiftUI
import SwiftData

/// The week, a line a day: what you're training and what's for dinner.
struct OneWeekPage: View {
    @Binding var zoom: OneZoom

    @AppStorage(OneThing.commuteKey) private var showCommute = true
    /// Weeks from this one.
    @State private var offset = 0

    init(zoom: Binding<OneZoom>) {
        _zoom = zoom
    }

    var body: some View {
        OneScope { data in page(data) }
    }

    private func page(_ data: OneData) -> some View {
        let days = data.week(of: shifted(data.now))
        let rows: [OneWeeks.Row] = days.map { row(for: $0, data) }
        return OnePage("", spacing: 12) {
            pager
            OneCard {
                ForEach(rows) { row in
                    if row.date != rows.first?.date { OneDivider() }
                    link(row)
                }
            }
            planButton(days)
            OneNote(OneWeeks.line(rows)).frame(maxWidth: .infinity)
        }
        .oneHeader(OneWeeks.title(offset: offset), subtitle: OneWeeks.range(days)) {
            OneZoomControl(zoom: $zoom)
        }
    }

    // MARK: Moving between weeks

    private func shifted(_ now: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: 7 * offset, to: now) ?? now
    }

    private var pager: some View {
        OnePager(back: OneWeeks.title(offset: offset - 1), forward: OneWeeks.title(offset: offset + 1),
                 home: abs(offset) > 1 ? OneWeeks.title(offset: 0) : nil,
                 canGoBack: offset > -52, canGoForward: offset < 8) { step in
            withAnimation(.snappy) { offset = step == 0 ? 0 : offset + step }
        }
    }

    // MARK: Rows

    private func row(for day: Date, _ data: OneData) -> OneWeeks.Row {
        let today = Calendar.current.startOfDay(for: data.now)
        let isPast = day < today
        let items = data.items(on: day)
        var workout = data.session(on: day)?.templateName
        if workout == nil, !isPast { workout = items.first { $0.kind == .workout }?.title }
        let dinner = OneWeeks.dinner(had: data.logged(.dinner, on: day).first, plan: data.plan(.dinner, on: day))
        return OneWeeks.Row(date: day, isToday: day == today, isPast: isPast, workout: workout,
                            travel: showCommute ? OneWeeks.travel(items) : [], dinner: dinner)
    }

    private func link(_ row: OneWeeks.Row) -> some View {
        NavigationLink {
            OneDayPage(day: row.date)
        } label: {
            HStack(spacing: 12) {
                dateBlock(row)
                VStack(alignment: .leading, spacing: 2) {
                    training(row)
                    dinnerName(row)
                }
                Spacer(minLength: 6)
                dinnerPicture(row.dinner)
            }
            .frame(minHeight: 66)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the day")
    }

    private func dateBlock(_ row: OneWeeks.Row) -> some View {
        VStack(spacing: 0) {
            Text(row.date.formatted(.dateTime.weekday(.abbreviated)))
                .font(.daily(size: 13, weight: .bold))
                .foregroundStyle(row.isToday ? Palette.bg : Palette.muted)
            Text(row.date.formatted(.dateTime.day()))
                .font(.daily(size: 20, weight: .bold))
                .foregroundStyle(row.isToday ? Palette.bg : Palette.ink)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 44, height: 54)
        .background(row.isToday ? Palette.ink : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func training(_ row: OneWeeks.Row) -> some View {
        HStack(spacing: 9) {
            if let workout = row.workout {
                Text(workout).font(.daily(size: 15, weight: .bold)).foregroundStyle(Palette.gymText).lineLimit(1)
            } else {
                Text("Rest").font(.daily(size: 15)).foregroundStyle(Palette.muted)
            }
            ForEach(Array(row.travel.enumerated()), id: \.offset) { _, symbol in
                Image(systemName: symbol)
                    .font(.daily(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.commuteText)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func dinnerName(_ row: OneWeeks.Row) -> some View {
        if let title = row.dinner.title {
            Text(title)
                .font(.daily(size: 17, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        } else {
            Text(row.isPast ? "No dinner saved" : "Pick a dinner")
                .font(.daily(size: 17))
                .foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder
    private func dinnerPicture(_ dinner: OneWeeks.Dinner) -> some View {
        switch dinner {
        case .home(let title):
            OneDish(name: title, size: 48)
        case .out:
            Image(systemName: "mappin.and.ellipse")
                .font(.daily(size: 18, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
        case .open:
            EmptyView()
        }
    }

    // MARK: Plan

    /// Next week from this one; the week on screen once you've moved ahead.
    private func planButton(_ days: [Date]) -> some View {
        let ahead = max(offset, 1)
        return NavigationLink {
            OnePlanPage(weeksAhead: ahead)
        } label: {
            Text(ahead == 1 ? "Plan next week" : "Plan " + OneWeeks.range(days))
        }
        .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
    }
}
#endif
