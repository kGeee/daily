#if os(iOS)
import SwiftUI
import SwiftData
import EventKit
import UserNotifications

/// What shows on Today: a list of switches.
struct OneExtrasSheet: View {
    @AppStorage(OneThing.waterKey) private var showWater = false
    @AppStorage(OneThing.caloriesKey) private var showCalories = false
    @AppStorage(OneThing.nowKey) private var showNow = true
    @AppStorage(OneThing.stepsKey) private var showSteps = false
    @AppStorage(OneThing.sleepKey) private var showSleep = false
    @AppStorage(OneThing.photoKey) private var showPhoto = false
    @AppStorage(OneThing.commuteKey) private var showCommute = true
    @AppStorage(Health.enabledKey) private var healthOn = false
    @State private var refused = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                OneSheetHeader("What shows on Today", detail: "Food and training are always there. Switch the rest on or off.")
                VStack(spacing: 0) {
                    foodAndNow
                    OneDivider()
                    health
                    OneDivider()
                    photoAndCommute
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.bg.ignoresSafeArea())
        .presentationDetents([.fraction(0.75), .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var foodAndNow: some View {
        OneSwitch("Water", symbol: "drop", isOn: $showWater)
        OneDivider()
        OneSwitch("Calories", symbol: "flame", isOn: $showCalories)
        OneDivider()
        OneSwitch("What’s on now", detail: "A live countdown, and your calendar", symbol: "calendar", isOn: $showNow)
    }

    @ViewBuilder
    private var health: some View {
        OneSwitch("Steps", symbol: "figure.walk", isOn: Binding(
            get: { showSteps && healthOn },
            set: { on in setHealth(on, $showSteps) }
        ))
        OneDivider()
        OneSwitch("Sleep", symbol: "moon", isOn: Binding(
            get: { showSleep && healthOn },
            set: { on in setHealth(on, $showSleep) }
        ))
        if refused {
            OneNote("Daily couldn’t reach Apple Health, so this stays off.")
                .padding(.bottom, 10)
        }
    }

    @ViewBuilder
    private var photoAndCommute: some View {
        OneSwitch("Daily photo", symbol: "camera", isOn: $showPhoto)
        OneDivider()
        OneSwitch("Commute", detail: "Your next ride and when to leave", symbol: "bus", isOn: $showCommute)
    }

    /// Steps and sleep come from Apple Health, so the first one you switch on asks for it.
    private func setHealth(_ on: Bool, _ key: Binding<Bool>) {
        refused = false
        if !on || healthOn {
            key.wrappedValue = on
            return
        }
        Task {
            let allowed = await Health.requestAccess()
            healthOn = allowed
            key.wrappedValue = allowed
            refused = !allowed
        }
    }
}

/// When your day's fixed points are.
struct OneDayTimesPage: View {
    private enum Field { case wake, breakfast, work, lunch, dinner, windDown, bed, prepStart, prepEnd }

    @AppStorage(Pref.wake) private var wake = Pref.wakeDefault
    @AppStorage(Pref.breakfast) private var breakfast = Pref.breakfastDefault
    @AppStorage(Pref.lunch) private var lunch = Pref.lunchDefault
    @AppStorage(Pref.dinner) private var dinner = Pref.dinnerDefault
    @AppStorage(Pref.windDown) private var windDown = Pref.windDownDefault
    @AppStorage(Pref.bedtime) private var bedtime = Pref.bedtimeDefault
    @AppStorage(Pref.prepStart) private var prepStart = Pref.prepStartDefault
    @AppStorage(Pref.prepEnd) private var prepEnd = Pref.prepEndDefault
    /// Read from your week, since each routine keeps its own. Nil when no day has work.
    @State private var workStart: Int?
    @State private var open: Field?

    var body: some View {
        OnePage("Your day") {
            OneCard {
                morning
                OneDivider()
                evening
            }
            OneNote("Daily uses these to line up meals and training.")
            OneTitle("Sunday meal prep")
            OneCard {
                row("From", .prepStart, $prepStart)
                OneDivider()
                row("Until", .prepEnd, $prepEnd)
            }
            OneNote("Shows on Sundays when you don’t work.")
        }
        .onAppear { workStart = savedWorkStart }
    }

    @ViewBuilder
    private var morning: some View {
        row("Wake up", .wake, $wake)
        OneDivider()
        row("Breakfast", .breakfast, $breakfast)
        if let workStart {
            OneDivider()
            row("Start work", .work, Binding(get: { workStart }, set: { new in setWork(new) }))
        }
    }

    @ViewBuilder
    private var evening: some View {
        row("Lunch", .lunch, $lunch)
        OneDivider()
        row("Dinner", .dinner, $dinner)
        OneDivider()
        row("Wind down", .windDown, $windDown)
        OneDivider()
        row("Bed", .bed, $bedtime)
    }

    private func row(_ title: String, _ field: Field, _ minutes: Binding<Int>) -> some View {
        let saving = Binding<Int>(
            get: { minutes.wrappedValue },
            set: { new in
                guard new != minutes.wrappedValue else { return }
                minutes.wrappedValue = new
                Pref.bump()
            }
        )
        return OneSettingTimeRow(title: title, minutes: saving, isOpen: open == field) {
            withAnimation(.snappy) { open = open == field ? nil : field }
        }
    }

    private var savedWorkStart: Int? {
        OneSetup.read(pattern: UserDefaults.standard.string(forKey: OneSetup.patternKey) ?? MySchedule.defaultPattern).workStart
    }

    private func setWork(_ minutes: Int) {
        guard let old = workStart else { return }
        OneSetup.moveWork(from: old, to: minutes)
        workStart = minutes
    }
}

/// Protein, calories, water and eating out.
struct OneFoodGoalsPage: View {
    private enum Field { case calories, water, out }

    @AppStorage(Pref.proteinGoal) private var protein = Pref.proteinGoalDefault
    @AppStorage(Pref.calorieGoal) private var calories = Pref.calorieGoalDefault
    @AppStorage(Pref.waterGoal) private var water = Pref.waterGoalDefault
    @AppStorage(Pref.eatOutGoal) private var eatOut = Pref.eatOutGoalDefault
    @AppStorage(OneThing.caloriesKey) private var showCalories = false
    @State private var open: Field?

    var body: some View {
        OnePage("Food goals") {
            proteinCard
            OneCard {
                OneSettingStepRow(title: "Calories", value: calories.formatted(), isOpen: open == .calories,
                                  onTap: { toggle(.calories) }, onStep: { change($calories, $0 * 50, 1200...4500) })
                OneDivider()
                OneSettingStepRow(title: "Water", value: "\(water) oz", isOpen: open == .water,
                                  onTap: { toggle(.water) }, onStep: { change($water, $0 * 8, 32...200) })
                OneDivider()
                OneSettingStepRow(title: "Eating out", value: eatOut == 0 ? "Not at all" : "Up to \(eatOut) a week",
                                  isOpen: open == .out,
                                  onTap: { toggle(.out) }, onStep: { change($eatOut, $0, 0...14) })
            }
            OneCard {
                OneSwitch("Show calories", detail: "Off shows protein only", isOn: $showCalories)
            }
        }
    }

    private var proteinCard: some View {
        OneHeroCard(fill: Palette.spotFood) {
            Text("Protein a day").font(.daily(size: 17)).opacity(0.92)
            HStack(spacing: 8) {
                OneSettingRound(symbol: "minus", label: "Less protein") { change($protein, -5, 40...300) }
                Text("\(protein) g")
                    .font(.daily(size: 56, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(protein) grams of protein")
                OneSettingRound(symbol: "plus", label: "More protein") { change($protein, 5, 40...300) }
            }
        }
    }

    private func toggle(_ field: Field) {
        withAnimation(.snappy) { open = open == field ? nil : field }
    }

    private func change(_ value: Binding<Int>, _ amount: Int, _ range: ClosedRange<Int>) {
        let new = OneSettingsWords.step(value.wrappedValue, by: amount, in: range)
        guard new != value.wrappedValue else { return }
        value.wrappedValue = new
        Pref.bump()
    }
}

/// Which calendars Daily reads and writes.
struct OneCalendarsPage: View {
    @Query private var events: [CustomEvent]
    @AppStorage(CalendarSync.showKey) private var show = false
    @AppStorage(CalendarSync.pushKey) private var push = false
    @AppStorage(CalendarSync.hiddenKey) private var hiddenRaw = ""
    @State private var denied = CalendarSync.wasDenied

    var body: some View {
        // Calendars added or renamed on the iPhone redraw the list.
        let _ = CalendarSync.shared.revision
        OnePage("Calendars") {
            OneCard {
                OneSwitch("Show my calendar", detail: "Your meetings and plans on Today", isOn: Binding(
                    get: { show && CalendarSync.hasAccess },
                    set: { on in setShow(on) }
                ))
            }
            if show && CalendarSync.hasAccess { calendarList }
            OneCard {
                OneSwitch("Add Daily’s events to my calendar", detail: "The events you add in Daily", isOn: Binding(
                    get: { push && CalendarSync.hasAccess },
                    set: { on in setPush(on) }
                ))
            }
            if denied {
                OneSettingRefused(text: "Calendar access is off for Daily. You can turn it on in the Settings app, under Calendars.")
            } else {
                OneNote("Uses the calendars on this iPhone, Google and Outlook included. Daily’s own events go into a calendar called Daily; switching that off removes it.")
            }
        }
    }

    @ViewBuilder
    private var calendarList: some View {
        let calendars = CalendarSync.shared.calendars()
        let hidden = Set(hiddenRaw.split(separator: ",").map(String.init))
        let first = calendars.first?.calendarIdentifier
        if calendars.isEmpty {
            OneNote("There are no calendars on this iPhone yet.")
        } else {
            OneCard {
                ForEach(calendars, id: \.calendarIdentifier) { calendar in
                    VStack(spacing: 0) {
                        if calendar.calendarIdentifier != first { OneDivider() }
                        calendarSwitch(calendar, isShown: !hidden.contains(calendar.calendarIdentifier))
                    }
                }
            }
        }
    }

    private func calendarSwitch(_ calendar: EKCalendar, isShown: Bool) -> some View {
        let id: String = calendar.calendarIdentifier
        let account: String = calendar.source.title
        return OneSwitch(calendar.title, detail: account, isOn: Binding(
            get: { isShown },
            set: { on in CalendarSync.setHidden(id, !on) }
        ))
    }

    private func setShow(_ on: Bool) {
        guard on else {
            show = false
            CalendarSync.shared.changed()
            return
        }
        Task {
            let allowed = await CalendarSync.shared.requestAccess()
            show = allowed
            denied = !allowed
            CalendarSync.shared.changed()
        }
    }

    private func setPush(_ on: Bool) {
        guard on else {
            push = false
            CalendarSync.shared.removeDailyCalendar()
            return
        }
        Task {
            let allowed = CalendarSync.hasAccess ? true : await CalendarSync.shared.requestAccess()
            push = allowed
            denied = !allowed
            if allowed { CalendarSync.shared.push(events) }
        }
    }
}

/// Steps and sleep in, workouts out.
struct OneHealthPage: View {
    @AppStorage(Health.enabledKey) private var healthOn = false
    @AppStorage(Health.stepGoalKey) private var stepGoal = Health.stepGoalDefault
    @AppStorage(Health.saveWorkoutsKey) private var saveWorkouts = false
    @State private var goalOpen = false
    @State private var refused = false

    var body: some View {
        OnePage("Apple Health") {
            OneCard {
                OneSwitch("Steps and sleep", detail: "Read from Apple Health", isOn: Binding(
                    get: { healthOn },
                    set: { on in setReading(on) }
                ))
                if healthOn {
                    OneDivider()
                    OneSettingStepRow(title: "Step goal", value: stepGoal.formatted(), isOpen: goalOpen,
                                      onTap: { withAnimation(.snappy) { goalOpen.toggle() } },
                                      onStep: { stepGoal = OneSettingsWords.step(stepGoal, by: $0 * 500, in: 2000...30000) })
                }
                OneDivider()
                OneSwitch("Save my workouts", detail: "Time and calories, when you finish one", isOn: Binding(
                    get: { saveWorkouts },
                    set: { on in setSaving(on) }
                ))
            }
            .disabled(!Health.isAvailable)
            if refused {
                OneNote("Daily couldn’t get access to Apple Health, so this stays off.")
            }
            OneNote("Pick what shows on Today under What shows on Today. To change what Daily can see, open the Health app and look for Daily under Apps.")
        }
    }

    private func setReading(_ on: Bool) {
        refused = false
        guard on else {
            healthOn = false
            return
        }
        Task {
            healthOn = await Health.requestAccess()
            refused = !healthOn
        }
    }

    private func setSaving(_ on: Bool) {
        refused = false
        guard on else {
            saveWorkouts = false
            return
        }
        Task {
            saveWorkouts = await Health.requestWorkoutAccess()
            refused = !saveWorkouts
        }
    }
}

/// What Daily tells you about.
struct OneRemindersPage: View {
    private enum Field { case lead, photo }

    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage(Pref.reminderLead) private var lead = Pref.reminderLeadDefault
    @AppStorage(CheckIn.onKey) private var checkInOn = false
    @AppStorage(CheckIn.timeKey) private var checkInTime = CheckIn.defaultTime
    @State private var open: Field?
    @State private var refused = false

    var body: some View {
        OnePage("Reminders") {
            OneCard {
                OneSwitch("Through the day", detail: "When to leave, your events, Sunday meal prep and winding down",
                          isOn: Binding(get: { remindersOn }, set: { on in setReminders(on) }))
                if remindersOn {
                    OneDivider()
                    OneSettingStepRow(title: "How early", detail: "For rides and events",
                                      value: OneSettingsWords.lead(lead), isOpen: open == .lead,
                                      onTap: { toggle(.lead) }, onStep: { changeLead($0 * 5) })
                }
            }
            OneCard {
                OneSwitch("Daily photo", detail: checkInOn ? "Every day at " + ClockTime(minutes: checkInTime).label : "Once a day, when you like",
                          isOn: Binding(get: { checkInOn }, set: { on in setCheckIn(on) }))
                if checkInOn {
                    OneDivider()
                    OneSettingTimeRow(title: "Remind me at", minutes: $checkInTime, isOpen: open == .photo) { toggle(.photo) }
                }
            }
            if refused {
                OneSettingRefused(text: "Notifications are off for Daily. You can turn them on in the Settings app.")
            } else {
                OneNote("While you train, Daily also tells you when your rest is over.")
            }
        }
        .onChange(of: checkInTime) { _, _ in Task { await CheckIn.updateReminder() } }
        .task { await checkPermission() }
    }

    private func toggle(_ field: Field) {
        withAnimation(.snappy) { open = open == field ? nil : field }
    }

    private func changeLead(_ amount: Int) {
        lead = OneSettingsWords.step(lead, by: amount, in: 0...60)
        Pref.bump()
    }

    private func setReminders(_ on: Bool) {
        guard on else {
            remindersOn = false
            return
        }
        refused = false
        Task {
            remindersOn = await Reminders.requestPermission()
            refused = !remindersOn
        }
    }

    private func setCheckIn(_ on: Bool) {
        refused = false
        Task {
            if on {
                checkInOn = await Reminders.requestPermission()
                refused = !checkInOn
            } else {
                checkInOn = false
            }
            await CheckIn.updateReminder()
        }
    }

    private func checkPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        refused = settings.authorizationStatus == .denied
    }
}

/// How workouts run: rest, the bar, your weight and how often.
struct OneWorkoutSettingsPage: View {
    private enum Field { case rest, bar, week }

    @AppStorage("pref.restSeconds") private var restSeconds = 90
    @AppStorage(Plates.barKey) private var bar: Double = 45
    @AppStorage(Burn.weightKey) private var bodyWeight: Double = 0
    @AppStorage(OneSetup.gymPerWeekKey) private var perWeek = 3
    @State private var open: Field?
    @FocusState private var typing: Bool

    var body: some View {
        OnePage("Workouts") {
            OneCard {
                OneSettingStepRow(title: "Rest between sets", value: "\(restSeconds) seconds", isOpen: open == .rest,
                                  onTap: { toggle(.rest) },
                                  onStep: { restSeconds = OneSettingsWords.step(restSeconds, by: $0 * 15, in: 30...300) })
                OneDivider()
                OneSettingStepRow(title: "The bar", detail: "For working out plates", value: "\(Coach.format(bar)) lb",
                                  isOpen: open == .bar, onTap: { toggle(.bar) },
                                  onStep: { bar = min(max(bar + Double($0) * 5, 15), 65) })
                OneDivider()
                OneSettingStepRow(title: "Workouts a week", detail: "Your goal for streaks", value: "\(perWeek > 0 ? perWeek : 3)",
                                  isOpen: open == .week, onTap: { toggle(.week) },
                                  onStep: { perWeek = OneSettingsWords.step(perWeek, by: $0, in: 1...7) })
                OneDivider()
                weightRow
            }
            OneNote("Your weight is only used to work out the calories a workout burns.")
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { typing = false }
            }
        }
    }

    private var weightRow: some View {
        OneRow("Body weight") {
            HStack(spacing: 5) {
                TextField("Add", value: Binding<Double?>(
                    get: { bodyWeight > 0 ? bodyWeight : nil },
                    set: { new in bodyWeight = max(new ?? 0, 0) }
                ), format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($typing)
                .frame(width: 70)
                Text("lb").foregroundStyle(Palette.muted)
            }
            .font(.daily(size: 15))
        }
    }

    private func toggle(_ field: Field) {
        typing = false
        withAnimation(.snappy) { open = open == field ? nil : field }
    }
}
#endif
