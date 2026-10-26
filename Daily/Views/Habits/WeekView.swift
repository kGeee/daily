import SwiftUI
import SwiftData

/// The Week tab: how the week is going (day scores, streaks, recap) and the planning screens that
/// used to be tabs of their own (Journal, Month, Focus, commute routines, Settings).
struct WeekView: View {
    @Query private var overrides: [DayTypeOverride]
    @Query private var checks: [BlockCheck]
    @Query private var water: [WaterEntry]
    @Query private var food: [FoodEntry]
    @Query private var events: [CustomEvent]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \JournalEntry.date, order: .reverse) private var journal: [JournalEntry]
    @Query private var restaurants: [Restaurant]
    @Query private var focusSessions: [FocusSession]
    @Query private var allSets: [SetLog]
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage(WeekGoal.key) private var weekGoal = ""
    @AppStorage(Pref.revision) private var revision = 0

    @State private var showRecap = false
    @State private var showStreaks = false
    @State private var showJournal = false
    @State private var showMonth = false
    @State private var showPlan = false
    @State private var showSettings = false

    private var builder: ScoreBuilder {
        ScoreBuilder(planner: DayPlanner(pattern: pattern, overrides: overrides), food: food, water: water,
                     checks: checks, events: events, sessions: sessions, journal: journal)
    }

    var body: some View {
        let _ = revision
        let b = builder
        let days = WeekView.thisWeek()
        let scores = days.map { b.score(for: $0) }
        let streaks = b.streaks().filter { $0.current > 0 }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader(eyebrow: rangeText(days), title: "Week")
                    if !weekGoal.isEmpty {
                        Label("This week: " + weekGoal, systemImage: "target")
                            .font(.daily(.footnote).weight(.bold))
                            .foregroundStyle(Palette.foodText)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(Palette.foodTint, in: Capsule())
                    }
                    scoreStrip(days: days, scores: scores)
                    summaryCard
                    if !streaks.isEmpty { streakCard(streaks) }
                    SectionLabel(text: "Plan and look back")
                        .padding(.top, 4)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                              spacing: 10) {
                        tile("Week recap", symbol: "sparkles", tint: Palette.food, detail: "Your week in a few cards") {
                            showRecap = true
                        }
                        tile("Plan the week", symbol: "list.bullet.clipboard", tint: Palette.commute,
                             detail: "Day types, meals and workouts") { showPlan = true }
                        tile("Journal", symbol: "book.pages.fill", tint: Palette.general,
                             detail: "\(journal.prefix { WeekView.isThisWeek($0.date) }.count) check-ins this week") {
                            showJournal = true
                        }
                        tile("Month", symbol: "calendar", tint: Palette.sleep, detail: "Plan further ahead") {
                            showMonth = true
                        }
                        link("Focus", symbol: "timer", tint: Palette.focus, detail: "Pomodoro and history") {
                            FocusView()
                        }
                        link("Commute", symbol: "tram.fill", tint: Palette.commute, detail: "Routes, trains and routines") {
                            CommuteView()
                        }
                    }
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape.fill")
                            .font(.daily(.subheadline).weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Palette.bg.ignoresSafeArea())
            .hideNavigationBar(true)
        }
        .sheet(isPresented: $showRecap) {
            RecapView(recap: b.recap(restaurants: restaurants, focus: focusSessions, allSets: allSets))
        }
        .sheet(isPresented: $showStreaks) { StreaksView(streaks: b.streaks()) }
        .sheet(isPresented: $showJournal) { JournalView() }
        .sheet(isPresented: $showMonth) { MonthView() }
        .sheet(isPresented: $showPlan) { WeekPlanView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    // MARK: Pieces

    /// Monday…Sunday of this week (or the calendar's week).
    static func thisWeek(now: Date = .now, calendar cal: Calendar = .current) -> [Date] {
        guard let week = cal.dateInterval(of: .weekOfYear, for: now) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: week.start) }
    }

    static func isThisWeek(_ date: Date, now: Date = .now) -> Bool {
        Calendar.current.isDate(date, equalTo: now, toGranularity: .weekOfYear)
    }

    private func rangeText(_ days: [Date]) -> String {
        guard let first = days.first, let last = days.last else { return "This week" }
        return first.formatted(.dateTime.month(.abbreviated).day()) + " – " + last.formatted(.dateTime.month(.abbreviated).day())
    }

    private func scoreStrip(days: [Date], scores: [DayScore]) -> some View {
        let today = Calendar.current.startOfDay(for: .now)
        return HStack(spacing: 0) {
            ForEach(Array(zip(days, scores).enumerated()), id: \.offset) { _, pair in
                let (day, score) = pair
                let future = day > today
                VStack(spacing: 6) {
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Calendar.current.isDateInToday(day) ? Palette.ink : Palette.muted)
                    if future {
                        Circle()
                            .strokeBorder(Palette.idle, style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                            .frame(width: 34, height: 34)
                    } else {
                        ScoreRings(score: score, size: 34)
                    }
                    Text(future ? " " : "\(score.points)")
                        .font(.daily(.caption2).weight(.heavy).monospacedDigit())
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Day scores this week")
    }

    private var summaryCard: some View {
        let workouts = sessions.filter { $0.finishedAt != nil && WeekView.isThisWeek($0.date) }.count
        let meals = food.filter { WeekView.isThisWeek($0.date) }
        let home = meals.filter { $0.source.isHome }.count
        let out = meals.filter { $0.source == .out }.count
        let focusMinutes = focusSessions.filter { WeekView.isThisWeek($0.start) }.reduce(0) { $0 + $1.seconds } / 60
        return HStack(spacing: 0) {
            stat("\(workouts)", workouts == 1 ? "workout" : "workouts")
            divider
            stat("\(home)", home == 1 ? "meal at home" : "meals at home")
            divider
            stat("\(out)", "eaten out")
            divider
            stat(focusMinutes >= 60 ? "\(focusMinutes / 60)h" : "\(focusMinutes)m", "focus")
        }
        .padding(.vertical, 14)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var divider: some View {
        Rectangle().fill(Palette.line).frame(width: 1, height: 32)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.daily(.title3).weight(.heavy).monospacedDigit())
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(.daily(.caption2))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private func streakCard(_ streaks: [ScoreBuilder.StreakSummary]) -> some View {
        Button {
            showStreaks = true
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel(text: "Streaks")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.faint)
                }
                ForEach(streaks) { s in
                    HStack(spacing: 10) {
                        Image(systemName: s.symbol)
                            .font(.daily(size: 13, weight: .bold))
                            .foregroundStyle(Palette.gym)
                            .frame(width: 22)
                        Text(s.title)
                            .font(.daily(.subheadline))
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Text("\(s.current) \(s.unit == "weeks" ? (s.current == 1 ? "week" : "weeks") : (s.current == 1 ? "day" : "days"))")
                            .font(.daily(.subheadline).weight(.heavy))
                            .foregroundStyle(Palette.gymText)
                    }
                }
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func tileLabel(_ title: String, symbol: String, tint: Color, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.daily(size: 15, weight: .bold))
                .foregroundStyle(Palette.onAccent)
                .frame(width: 34, height: 34)
                .background(tint, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.daily(.subheadline).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func tile(_ title: String, symbol: String, tint: Color, detail: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            tileLabel(title, symbol: symbol, tint: tint, detail: detail)
        }
        .buttonStyle(.plain)
    }

    private func link<Destination: View>(_ title: String, symbol: String, tint: Color, detail: String,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
                .hideNavigationBar(false)
        } label: {
            tileLabel(title, symbol: symbol, tint: tint, detail: detail)
        }
        .buttonStyle(.plain)
    }
}
