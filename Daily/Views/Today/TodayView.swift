import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Query private var overrides: [DayTypeOverride]
    @Query private var checks: [BlockCheck]
    @Query private var water: [WaterEntry]
    @Query private var food: [FoodEntry]
    @Query private var events: [CustomEvent]
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var editingEvent: CustomEvent?
    @State private var showNewEvent = false
    @State private var showWeekPlan = false
    @State private var showMonth = false
    @State private var showJournal = false
    @State private var showVoice = false
    @State private var checkInPhoto: JournalView.PhotoDraft?
    @Query(sort: \JournalEntry.date, order: .reverse) private var journal: [JournalEntry]
    @State private var showReview = false
    @State private var showSettings = false
    @State private var stepEdit: StepDayEdit?
    @Query private var plans: [MealPlan]
    @Query private var restaurants: [Restaurant]
    @Query private var focusSessions: [FocusSession]
    @Query private var allSets: [SetLog]
    @AppStorage(WeekGoal.key) private var weekGoal = ""
    @State private var showScore = false
    @State private var showStreaks = false
    @State private var celebrating = false
    /// Show the finished blocks that are folded into "N done" on today's timeline.
    @State private var showDone = false
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Health.enabledKey) private var healthOn = false
    @State private var steps: Int?
    @State private var sleep: TimeInterval?
    @AppStorage(Pref.revision) private var revision = 0
    #if os(iOS)
    @AppStorage(OneThing.onKey) private var oneThing = true
    @Environment(\.openTab) private var openTab
    /// The whole day, opened from One thing's thin line.
    @State private var showDay = false
    @State private var showWeek = false
    /// The day this page last opened on, so a new morning starts on today.
    @State private var openedOn = Calendar.current.startOfDay(for: .now)
    #endif

    private var planner: DayPlanner { DayPlanner(pattern: pattern, overrides: overrides) }
    private var dayKey: String { DayKey.of(selectedDay) }
    private var scoreBuilder: ScoreBuilder {
        ScoreBuilder(planner: planner, food: food, water: water, checks: checks, events: events,
                     sessions: sessions, journal: journal)
    }

    var body: some View {
        let _ = revision
        let builder = scoreBuilder
        let dayScore = builder.score(for: selectedDay, steps: healthOn ? steps : nil)
        let todayClosed = builder.score(for: .now, steps: healthOn && Calendar.current.isDateInToday(selectedDay) ? steps : nil).isClosed
        let streaks = builder.streaks()
        TimelineView(.everyMinute) { tl in
            #if os(macOS)
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        header
                        WeekStrip(selected: $selectedDay, planner: planner)
                        timeline(now: tl.date)
                    }
                    .padding(20)
                }
                .frame(maxWidth: .infinity)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        sideColumn(now: tl.date, dayScore: dayScore, streaks: streaks)
                    }
                    .padding(.vertical, 20)
                    .padding(.trailing, 20)
                }
                .frame(width: 370)
            }
            .background(Palette.bg.ignoresSafeArea())
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showVoice = true
                    } label: {
                        Label("Plan by voice", systemImage: "mic")
                    }
                    Button {
                        showNewEvent = true
                    } label: {
                        Label("New event", systemImage: "plus")
                    }
                }
            }
            #else
            // `openedOn` keeps this page up when the clock passes midnight with the app open.
            if oneThing, !showDay, selectedDay == openedOn || Calendar.current.isDate(selectedDay, inSameDayAs: tl.date) {
                OneThingView(planner: planner, now: tl.date,
                             onOpenDay: { withAnimation(.snappy) { showDay = true } },
                             onWeek: { if !openTab(.week) { showWeek = true } },
                             onMonth: { showMonth = true })
            } else {
                // Now → score → timeline → the rest. Voice lives in the + sheet ("Say it").
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if oneThing { backToToday }
                        header
                        WeekStrip(selected: $selectedDay, planner: planner)
                        nowSection(now: tl.date)
                        scoreSection(dayScore, streaks: streaks)
                        timeline(now: tl.date)
                        soFarSection(now: tl.date)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .background(Palette.bg.ignoresSafeArea())
            }
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $showWeek) { WeekView() }
        #endif
        .task(id: "\(healthOn)|\(dayKey)") { await loadHealth() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                #if os(iOS)
                startNewDay()
                #endif
                Task { await loadHealth() }
            }
        }
        .sheet(isPresented: $showWeekPlan) {
            WeekPlanView()
        }
        .sheet(isPresented: $showVoice) {
            VoicePlanSheet(day: selectedDay)
        }
        .sheet(isPresented: $showJournal) {
            JournalView()
        }
        .sheet(item: $checkInPhoto) { draft in
            CheckInSheet(photo: draft.data)
        }
        .sheet(isPresented: $showMonth) {
            MonthView { day in selectedDay = day }
        }
        .sheet(isPresented: $showReview) {
            RecapView(recap: builder.recap(restaurants: restaurants, focus: focusSessions, allSets: allSets))
        }
        .sheet(isPresented: $showScore) {
            ScoreDetailSheet(score: dayScore, bestThisWeek: bestThisWeek(builder))
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showStreaks) {
            StreaksView(streaks: streaks)
        }
        .overlay {
            if celebrating {
                DayClosedOverlay(score: builder.score(for: .now),
                                 closedThisWeek: closedThisWeek(builder),
                                 streak: streaks.first { $0.id == "closed" }?.current ?? 0) {
                    withAnimation(.snappy) { celebrating = false }
                }
            }
        }
        .onAppear { celebrateIfClosed(todayClosed) }
        .onChange(of: todayClosed) { _, closed in celebrateIfClosed(closed) }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(item: $stepEdit) { edit in
            StepDayEditor(edit: edit)
        }
        .sheet(isPresented: $showNewEvent) {
            EventEditor(event: nil, defaultDay: selectedDay)
        }
        .sheet(item: $editingEvent) { event in
            EventEditor(event: event, defaultDay: selectedDay)
        }
    }

    // MARK: Score

    /// Now, check-in, score, stats and nudges. Under the week strip on iPhone; its own column on the Mac.
    @ViewBuilder
    private func sideColumn(now: Date, dayScore: DayScore, streaks: [ScoreBuilder.StreakSummary]) -> some View {
        nowSection(now: now)
        scoreSection(dayScore, streaks: streaks)
        soFarSection(now: now)
    }

    /// The NOW card (today only).
    @ViewBuilder
    private func nowSection(now: Date) -> some View {
        if Calendar.current.isDateInToday(selectedDay) {
            NowCard(items: WidgetSync.timelineItems(planner: planner, plans: plans, checks: checks,
                                                    events: events, now: now, days: 2),
                    now: now) { item in
                markDone(item)
            }
        }
    }

    /// Everything below the timeline on iPhone: check-in, stats and the evening/Sunday nudges.
    @ViewBuilder
    private func soFarSection(now: Date) -> some View {
        if Calendar.current.isDateInToday(selectedDay) {
            CheckInCard(entries: journal, meals: food, now: now,
                        onOpenJournal: { showJournal = true },
                        onPhoto: { data in checkInPhoto = JournalView.PhotoDraft(data: data) })
        }
        statsRow
        goalsRow
        if Calendar.current.isDateInToday(selectedDay),
           Calendar.current.component(.weekday, from: now) == 1 {
            recapBanner
        }
        if Calendar.current.isDateInToday(selectedDay),
           Calendar.current.component(.hour, from: now) >= 17 {
            tomorrowCard(now: now)
        }
    }

    // MARK: First day

    /// Nothing logged or checked yet anywhere: a brand-new user.
    private var isFirstDay: Bool {
        food.isEmpty && sessions.isEmpty && checks.isEmpty && journal.isEmpty
    }

    /// Instead of a score of zeros on day one: what's planned, and how to start.
    private var firstDayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("YOUR PLAN IS READY")
                .font(.daily(.caption).weight(.heavy))
                .tracking(0.6)
                .foregroundStyle(Palette.onAccent.opacity(0.75))
            Text("Check off your first block to start your day score.")
                .font(.daily(.title3).weight(.heavy))
                .foregroundStyle(Palette.onAccent)
                .fixedSize(horizontal: false, vertical: true)
            #if os(iOS)
            if !healthOn && Health.isAvailable {
                Button {
                    Task { healthOn = await Health.requestAccess() }
                } label: {
                    Label("Fill in steps and sleep from Apple Health", systemImage: "heart.fill")
                        .font(.daily(.footnote).weight(.bold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(Palette.card, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            #endif
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var recapBanner: some View {
        Button {
            showReview = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                Text("Your week recap is ready")
                    .font(.daily(.subheadline).weight(.bold))
                Spacer()
                Image(systemName: "chevron.right").font(.daily(.caption).weight(.bold))
            }
            .foregroundStyle(Palette.foodText)
            .padding(14)
            .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func scoreSection(_ score: DayScore, streaks: [ScoreBuilder.StreakSummary]) -> some View {
        let showGoal = !weekGoal.isEmpty
            && Calendar.current.isDate(selectedDay, equalTo: .now, toGranularity: .weekOfYear)
        return VStack(alignment: .leading, spacing: 10) {
            if isFirstDay {
                firstDayCard
            } else {
                DayScoreCard(score: score, streaks: streaks,
                             onOpenScore: { showScore = true },
                             onOpenStreaks: { showStreaks = true })
            }
            if showGoal {
                Label("This week: " + weekGoal, systemImage: "target")
                    .font(.daily(.footnote).weight(.bold))
                    .foregroundStyle(Palette.foodText)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Palette.foodTint, in: Capsule())
            }
        }
    }

    /// Steps for the selected day and the sleep that led into it, from Apple Health.
    private func loadHealth() async {
        guard healthOn else {
            steps = nil
            sleep = nil
            return
        }
        steps = await Health.steps(on: selectedDay)
        sleep = await Health.sleep(endingOn: selectedDay)
    }

    /// Confetti the first time today earns every point.
    private func celebrateIfClosed(_ closed: Bool) {
        let key = "celebrated." + DayKey.of(.now)
        guard closed, !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        withAnimation(.snappy) { celebrating = true }
    }

    private func thisWeekSoFar() -> [Date] {
        let cal = Calendar.current
        guard let week = cal.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        let today = cal.startOfDay(for: .now)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: week.start) }.filter { $0 <= today }
    }

    private func closedThisWeek(_ builder: ScoreBuilder) -> Int {
        thisWeekSoFar().filter { builder.score(for: $0).isClosed }.count
    }

    private func bestThisWeek(_ builder: ScoreBuilder) -> (day: Date, score: Int)? {
        let scored = thisWeekSoFar().map { (day: $0, score: builder.score(for: $0).score) }
        return scored.count > 1 ? scored.max { $0.score < $1.score } : nil
    }

    #if os(iOS)
    /// Coming back on a later day opens on today, not on the day you left.
    private func startNewDay() {
        let today = Calendar.current.startOfDay(for: .now)
        guard oneThing, today != openedOn else { return }
        openedOn = today
        selectedDay = today
        showDay = false
    }

    /// From the whole day (or another day) back to the one thing.
    private var backToToday: some View {
        Button {
            withAnimation(.snappy) {
                selectedDay = Calendar.current.startOfDay(for: .now)
                showDay = false
            }
        } label: {
            Label("Today", systemImage: "chevron.left")
                .font(.daily(size: 17, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .padding(.bottom, -14)
    }
    #endif

    // MARK: Header

    /// Date with the day type beside the weekday; Month and a "more" menu on the right.
    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    SectionLabel(text: selectedDay.formatted(.dateTime.weekday(.wide)))
                    dayTypeMenu
                }
                Text(selectedDay.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.daily(size: 30, weight: .heavy))
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            Button {
                showMonth = true
            } label: {
                headerIcon("calendar")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Month")
            Menu {
                Button("Check in", systemImage: "camera") { checkInPhoto = JournalView.PhotoDraft(data: nil) }
                Button("Journal", systemImage: "book.pages") { showJournal = true }
                Button("Plan the week", systemImage: "list.bullet.clipboard") { showWeekPlan = true }
                Divider()
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            } label: {
                headerIcon("ellipsis")
            }
            .accessibilityLabel("More")
        }
        .padding(.top, 8)
    }

    private func headerIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.daily(.headline))
            .foregroundStyle(Palette.ink)
            .frame(width: 38, height: 38)
            .background(Palette.card, in: Circle())
    }

    /// Small chip next to the weekday: tap to change what kind of day it is.
    private var dayTypeMenu: some View {
        let type = planner.type(for: selectedDay)
        return Menu {
            ForEach(DayType.allCases) { t in
                Button(t.title) { setType(t) }
            }
            Divider()
            Button("Day off", systemImage: "sun.max") { setType(nil) }
        } label: {
            HStack(spacing: 5) {
                Circle().fill(type?.color ?? Palette.idle).frame(width: 7, height: 7)
                Text(type?.title ?? "Day off")
                    .font(.daily(.caption).weight(.bold))
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.daily(size: 9, weight: .bold))
            }
            .foregroundStyle(type == nil ? Palette.muted : Palette.ink)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background((type?.color ?? Palette.idle).opacity(0.14), in: Capsule())
        }
        .accessibilityLabel("Kind of day: " + (type?.title ?? "Day off"))
    }

    private func setType(_ type: DayType?) {
        let raw = type?.rawValue ?? DayPlanner.off
        if let existing = overrides.first(where: { $0.dayKey == dayKey }) {
            existing.typeRaw = raw
        } else {
            context.insert(DayTypeOverride(dayKey: dayKey, typeRaw: raw))
        }
    }

    // MARK: Stats

    private var waterToday: Int {
        water.filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
            .reduce(0) { $0 + $1.ounces }
    }

    private var ateOutThisWeek: Int {
        guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: selectedDay) else { return 0 }
        return food.filter { week.contains($0.date) && $0.source == .out }.count
    }

    private var statsRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Water").font(.daily(.caption).weight(.bold)).foregroundStyle(Palette.waterText)
                (Text("\(waterToday)").foregroundStyle(Palette.ink)
                 + Text("/\(MySchedule.waterGoalOz) oz").foregroundStyle(Palette.muted))
                    .font(.daily(.footnote).weight(.bold))
                Spacer(minLength: 0)
                Button {
                    addWater(8)
                } label: {
                    Text("+8")
                        .font(.daily(.caption).weight(.heavy))
                        .foregroundStyle(Palette.waterText)
                        .frame(width: 44, height: 32)
                        .background(Palette.waterTint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Add 16 oz") { addWater(16) }
                    Button("Add 24 oz") { addWater(24) }
                    Button("Undo last", role: .destructive) { undoWater() }
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(height: 40)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if healthOn {
                // Nothing to show is better than a dash.
                if let steps {
                    statPill(label: "Steps", value: steps.formatted(), color: Palette.foodText)
                }
                if let sleep {
                    statPill(label: "Slept", value: Health.sleepLabel(sleep), color: Palette.sleepText)
                }
            } else {
                statPill(label: "Ate out", value: "\(ateOutThisWeek)×", color: Palette.gymText)
            }
        }
    }

    private var goalsRow: some View {
        let todays = food.filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
        let calories = todays.compactMap { $0.calories }.reduce(0, +)
        let protein = todays.compactMap { $0.protein }.reduce(0, +)
        return HStack(spacing: 8) {
            goalPill(label: "Cal", value: "\(calories.formatted())/\(MySchedule.calorieGoal.formatted())",
                     progress: Double(calories) / Double(max(MySchedule.calorieGoal, 1)), color: Palette.food)
            goalPill(label: "Protein", value: "\(protein)/\(MySchedule.proteinGoal)g",
                     progress: Double(protein) / Double(max(MySchedule.proteinGoal, 1)), color: Palette.food)
        }
    }

    private func goalPill(label: String, value: String, progress: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label).font(.daily(.caption2).weight(.bold)).foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
                Text(value).font(.daily(.caption).weight(.bold)).foregroundStyle(Palette.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            GoalBar(progress: progress, color: color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func statPill(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.daily(.caption).weight(.bold)).foregroundStyle(color)
            Text(value).font(.daily(.footnote).weight(.bold)).foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func addWater(_ oz: Int) {
        let date = Calendar.current.isDateInToday(selectedDay)
            ? Date()
            : Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: selectedDay) ?? selectedDay
        context.insert(WaterEntry(date: date, ounces: oz))
    }

    private func undoWater() {
        let todays = water.filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
        if let last = todays.max(by: { $0.date < $1.date }) {
            context.delete(last)
        }
    }

    // MARK: Timeline

    private func note(for slot: MealSlot) -> String? {
        let names = food
            .filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) && $0.slot == slot }
            .map { $0.source == .out ? "\($0.name) (out)" : $0.name }
        if !names.isEmpty { return names.joined(separator: ", ") }
        return plannedTitle(for: slot, on: selectedDay).map { "Planned: " + $0 }
    }

    private func plannedTitle(for slot: MealSlot, on day: Date) -> String? {
        let key = DayKey.of(day)
        return plans.first { $0.dayKey == key && $0.slot == slot }?.title
    }

    // MARK: Tomorrow

    private func tomorrowCard(now: Date) -> some View {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        let type = planner.type(for: tomorrow)
        let firstOut = planner.blocks(for: tomorrow, lunchNote: nil, dinnerNote: nil).first { $0.isDeparture }
        let lunch = plannedTitle(for: .lunch, on: tomorrow)
        let nextWorkout = WorkoutTemplate.nextName(templates: templates, sessions: sessions)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(text: "Tomorrow · " + (type?.title ?? tomorrow.formatted(.dateTime.weekday(.wide))))
                Spacer()
                Button("Plan week") { showWeekPlan = true }
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.commuteText)
            }
            if let firstOut {
                checklistLine(symbol: firstOut.symbol, color: Palette.commute,
                              text: firstOut.title + " " + (firstOut.isEstimate ? "~" : "")
                                + firstOut.start.formatted(date: .omitted, time: .shortened)
                                + " · leave by " + (firstOut.leaveBy ?? firstOut.start).formatted(date: .omitted, time: .shortened))
                checklistLine(symbol: "alarm", color: Palette.sleep,
                              text: "Up at " + MySchedule.wake.label + ", so bed by " + MySchedule.bedtime.label)
            }
            if type == .gym {
                checklistLine(symbol: "bag", color: Palette.gym,
                              text: "Pack your gym bag" + (nextWorkout.map { " · \($0) day" } ?? ""))
            }
            if type != nil {
                checklistLine(symbol: "takeoutbag.and.cup.and.straw", color: Palette.food,
                              text: lunch.map { "Lunch: " + $0 + (($0 == MealPlan.eatOut) ? "" : ". Pack it tonight") }
                                ?? "No lunch planned yet")
            }
            let tomorrowEvents = events.filter { $0.occurs(on: tomorrow) }.map { $0.block(on: tomorrow) }.sorted { $0.start < $1.start }
            ForEach(tomorrowEvents) { event in
                checklistLine(symbol: event.symbol, color: event.category.color,
                              text: event.start.formatted(date: .omitted, time: .shortened) + " · " + event.title)
            }
        }
        .card()
    }

    private func checklistLine(symbol: String, color: Color, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.daily(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 22)
            Text(text)
                .font(.daily(.footnote))
                .foregroundStyle(Palette.ink)
        }
    }

    private func isDone(_ block: TimelineBlock) -> Bool {
        checks.contains { $0.dayKey == dayKey && $0.blockID == block.id }
    }

    private func toggle(_ block: TimelineBlock) {
        if let existing = checks.first(where: { $0.dayKey == dayKey && $0.blockID == block.id }) {
            context.delete(existing)
        } else {
            context.insert(BlockCheck(dayKey: dayKey, blockID: block.id))
        }
    }

    private func markDone(_ item: SharedStore.Item) {
        guard !checks.contains(where: { $0.dayKey == item.dayKey && $0.blockID == item.blockID }) else { return }
        context.insert(BlockCheck(dayKey: item.dayKey, blockID: item.blockID))
    }

    private func badge(for block: TimelineBlock, now: Date, isToday: Bool) -> String? {
        guard isToday, block.isDeparture, !isDone(block) else { return nil }
        let minutes = Int((block.leaveBy ?? block.start).timeIntervalSince(now) / 60)
        guard minutes >= 0, minutes <= 90 else { return nil }
        return minutes == 0 ? "Leaving now" : "Leave in \(minutes) min"
    }

    /// What to show on the gym block: today's workout if started, else the next one in rotation.
    private var gymNote: String? {
        if let today = sessions.first(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }) {
            return today.finishedAt == nil ? "\(today.templateName) day · in progress" : "\(today.templateName) day · done"
        }
        return WorkoutTemplate.nextName(templates: templates, sessions: sessions).map { "\($0) day" }
    }

    private func items(now: Date) -> [TimelineItem] {
        let blocks = planner.blocks(for: selectedDay, lunchNote: note(for: .lunch), dinnerNote: note(for: .dinner),
                                    gymNote: gymNote, events: events, calendar: true)
        var result: [TimelineItem] = []
        var latestEnd: Date?
        let isToday = Calendar.current.isDateInToday(selectedDay)
        var nowPlaced = !isToday

        // Today: finished blocks that are behind you fold into one "N done" row at the top.
        let folded = isToday && !showDone
            ? TimelineFold.folded(blocks.map { (id: $0.id, start: $0.start, end: $0.end, done: isDone($0)) }, now: now)
            : []
        if !folded.isEmpty {
            let titles = blocks.filter { folded.contains($0.id) }.map(\.title)
            result.append(.doneGroup(count: titles.count, titles: titles))
        }

        for block in blocks {
            if let latestEnd {
                let gap = block.start.timeIntervalSince(latestEnd)
                if gap >= 90 * 60 {
                    result.append(.free(id: "free-" + block.id, minutes: Int(gap / 60)))
                }
            }
            if !nowPlaced && block.start > now {
                result.append(.now)
                nowPlaced = true
            }
            if folded.contains(block.id) {
                let end = block.end ?? block.start.addingTimeInterval(30 * 60)
                latestEnd = max(latestEnd ?? end, end)
                continue
            }
            result.append(.block(block))
            let end = block.end ?? block.start.addingTimeInterval(30 * 60)
            latestEnd = max(latestEnd ?? end, end)
        }
        if !nowPlaced { result.append(.now) }
        return result
    }

    private func timeline(now: Date) -> some View {
        let isToday = Calendar.current.isDateInToday(selectedDay)
        let allDay = CalendarSync.shared.allDay(on: selectedDay)
        _ = CalendarSync.shared.revision   // redraw when the calendar changes

        return VStack(alignment: .leading, spacing: 0) {
            if !allDay.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(allDay.enumerated()), id: \.offset) { _, title in
                            Label(title, systemImage: "calendar")
                                .font(.daily(.caption).weight(.bold))
                                .foregroundStyle(Palette.general)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(Palette.generalTint, in: Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 8)
            }
            ForEach(items(now: now)) { item in
                switch item {
                case .now:
                    NowLine(time: now)
                case .free(_, let minutes):
                    FreeRow(minutes: minutes)
                case .doneGroup(let count, let titles):
                    Button {
                        withAnimation(.snappy) { showDone = true }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark")
                                .font(.daily(size: 11, weight: .heavy))
                                .foregroundStyle(Palette.onAccent)
                                .frame(width: 22, height: 22)
                                .background(Palette.ink, in: Circle())
                            Text("\(count) done · " + titles.joined(separator: ", "))
                                .font(.daily(.subheadline).weight(.semibold))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.down")
                                .font(.daily(.caption).weight(.bold))
                                .foregroundStyle(Palette.faint)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(count) done. Show them")
                case .block(let block):
                    TimelineRow(block: block,
                                done: isDone(block),
                                badge: badge(for: block, now: now, isToday: isToday)) {
                        toggle(block)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let id = block.eventID {
                            editingEvent = events.first { $0.id == id }
                        } else if block.calendarTitle != nil {
                            Platform.openCalendar(at: block.start)
                        } else {
                            stepEdit = StepDayEdit(block: block, day: selectedDay)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.trailing, 4)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

enum TimelineItem: Identifiable {
    case block(TimelineBlock)
    case now
    case free(id: String, minutes: Int)
    case doneGroup(count: Int, titles: [String])

    var id: String {
        switch self {
        case .block(let block): return block.id
        case .now: return "now"
        case .free(let id, _): return id
        case .doneGroup: return "done-group"
        }
    }
}

/// Which finished blocks fold away on today's timeline.
enum TimelineFold {
    /// Ids of blocks that are checked off and already over (needs at least two, or there's nothing to tidy).
    static func folded(_ blocks: [(id: String, start: Date, end: Date?, done: Bool)], now: Date) -> Set<String> {
        let ids = blocks.filter { b in
            b.done && (b.end ?? b.start.addingTimeInterval(30 * 60)) <= now
        }.map(\.id)
        return ids.count >= 2 ? Set(ids) : []
    }
}

struct FreeRow: View {
    let minutes: Int

    private var label: String {
        let h = minutes / 60
        let m = minutes % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    var body: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 50, height: 1)
            VLine()
                .stroke(Palette.idle, style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                .frame(width: 44)
            (Text(label).font(.daily(.footnote).weight(.bold)).foregroundStyle(Palette.commuteText)
             + Text(" free").font(.daily(.footnote)).foregroundStyle(Palette.muted))
            Spacer()
        }
        .frame(height: 36)
        .padding(.leading, 4)
    }
}

// MARK: - Pieces

struct WeekStrip: View {
    @Binding var selected: Date
    let planner: DayPlanner

    private var days: [Date] {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: .weekOfYear, for: selected)?.start else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let cal = Calendar.current
                let isSelected = cal.isDate(day, inSameDayAs: selected)
                let isToday = cal.isDateInToday(day)
                Button {
                    selected = cal.startOfDay(for: day)
                } label: {
                    VStack(spacing: 4) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.daily(.caption))
                            .foregroundStyle(Palette.muted)
                        Text(day.formatted(.dateTime.day()))
                            .font(.daily(size: 17, weight: .bold))
                            .foregroundStyle(isSelected ? Palette.onAccent : (isToday ? Palette.commuteText : Palette.ink))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(isSelected ? Palette.commute : Color.clear))
                        Circle()
                            .fill(dotColor(for: day))
                            .frame(width: 7, height: 7)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func dotColor(for day: Date) -> Color {
        if let type = planner.type(for: day) { return type.color }
        return Calendar.current.component(.weekday, from: day) == 1 ? Palette.food : Palette.idle
    }
}

struct NowLine: View {
    let time: Date

    var body: some View {
        HStack(spacing: 10) {
            Text(time.formatted(date: .omitted, time: .shortened))
                .font(.daily(.caption2).weight(.heavy))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 50, alignment: .trailing)
            Capsule()
                .fill(Palette.commute)
                .frame(height: 2)
        }
        .frame(height: 20)
        .padding(.leading, 4)
        .padding(.trailing, 12)
    }
}

struct TimelineRow: View {
    let block: TimelineBlock
    let done: Bool
    let badge: String?
    let onToggle: () -> Void

    private var timeLabel: String {
        var s = block.start.formatted(date: .omitted, time: .shortened)
        if let end = block.end {
            s += " – " + end.formatted(date: .omitted, time: .shortened)
        }
        if block.isEstimate { s += " · est." }
        return s
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            // With AM/PM: "7:00" alone can't tell morning from evening.
            Text(block.start.formatted(date: .omitted, time: .shortened))
                .font(.daily(.caption2).weight(.semibold))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 50, alignment: .trailing)
                .padding(.top, 15)

            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(done ? block.category.color : Palette.circle)
                    Image(systemName: block.symbol)
                        .font(.daily(size: 18, weight: .semibold))
                        .foregroundStyle(done ? Palette.onAccent : block.category.color)
                }
                .frame(width: 44, height: 44)
                VLine()
                    .stroke(block.category.color.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    .frame(width: 2)
                    .frame(minHeight: 12, maxHeight: .infinity)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(timeLabel)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
                Text(block.title)
                    .font(.daily(.body).weight(.bold))
                    .foregroundStyle(done ? Palette.faint : Palette.ink)
                    .strikethrough(done)
                if !block.subtitle.isEmpty {
                    Text(block.subtitle)
                        .font(.daily(.footnote))
                        .foregroundStyle(Palette.muted)
                }
                if let badge {
                    Text(badge)
                        .font(.daily(.caption2).weight(.heavy))
                        .foregroundStyle(Palette.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.commute, in: Capsule())
                        .padding(.top, 4)
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onToggle) {
                ZStack {
                    Circle()
                        .strokeBorder(block.category.color, lineWidth: 2)
                        .background(Circle().fill(done ? block.category.color : Color.clear))
                    if done {
                        Image(systemName: "checkmark")
                            .font(.daily(size: 12, weight: .heavy))
                            .foregroundStyle(Palette.onAccent)
                    }
                }
                .frame(width: 26, height: 26)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Mark \(block.title) not done" : "Mark \(block.title) done")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 4)
    }
}
