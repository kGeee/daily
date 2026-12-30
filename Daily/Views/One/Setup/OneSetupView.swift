#if os(iOS)
import SwiftUI
import SwiftData
import UserNotifications

/// First run in the new look: a few taps, then today. Also opened from Settings → More → "Set up my day
/// again", where it starts from what you have and saves nothing until the last button.
struct OneSetupView: View {
    let onDone: () -> Void
    /// Adds a way out without saving. Nil on a first run.
    let onCancel: (() -> Void)?

    private enum Step: Int { case welcome, train, extras, commute, allow, day }
    private enum Clock { case training, workStart, workEnd }

    @State private var draft: OneSetup.Draft
    @State private var step: Step = .welcome
    @State private var openClock: Clock?
    @State private var calendar: OneSetupAccess = .ask
    @State private var reminders: OneSetupAccess = .ask
    @State private var health: OneSetupAccess = .ask
    /// Health was turned on here, so its two rows go on Today.
    @State private var healthIsNew = false
    /// Allowing the calendar switches it on right away, for the finished day; leaving switches it back.
    @State private var calendarShown = UserDefaults.standard.bool(forKey: CalendarSync.showKey)

    init(onDone: @escaping () -> Void, onCancel: (() -> Void)? = nil) {
        self.onDone = onDone
        self.onCancel = onCancel
        _draft = State(initialValue: OneSetup.draft())
    }

    var body: some View {
        Group {
            if step == .welcome { welcome } else { page }
        }
        .foregroundStyle(Palette.ink)
        .task { await readAccess() }
    }

    // MARK: Moving through it

    private var steps: [Step] {
        draft.commute ? [.train, .extras, .commute, .allow, .day] : [.train, .extras, .allow, .day]
    }

    private var position: Int { steps.firstIndex(of: step) ?? 0 }

    private var canGoOn: Bool { step != .commute || !draft.modes.isEmpty }

    private func next() {
        openClock = nil
        guard position + 1 < steps.count else {
            finish()
            return
        }
        withAnimation(.snappy) { step = steps[position + 1] }
    }

    private func back() {
        openClock = nil
        withAnimation(.snappy) { step = position == 0 ? .welcome : steps[position - 1] }
    }

    private func cancel() {
        if UserDefaults.standard.bool(forKey: CalendarSync.showKey) != calendarShown {
            UserDefaults.standard.set(calendarShown, forKey: CalendarSync.showKey)
            CalendarSync.shared.changed()
        }
        onCancel?()
    }

    // MARK: Welcome

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            DaySlices(now: 1, symbol: "fork.knife", fill: Palette.spotFood)
                .frame(maxWidth: .infinity)
                .frame(height: 230)
            Spacer(minLength: 24)
            Text("Daily")
                .font(.daily(size: 46, weight: .bold))
                .tracking(-1.6)
                .accessibilityAddTraits(.isHeader)
            Text("Your next meal, workout or ride, one thing at a time.")
                .font(.daily(size: 17))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 36)
                .padding(.bottom, 18)
            Button("Set up my day") { withAnimation(.snappy) { step = .train } }
                .buttonStyle(SpotButtonStyle())
            Text("Takes about a minute. No account needed.")
                .font(.daily(size: 14))
                .opacity(0.9)
                .padding(.top, 16)
            if onCancel != nil { OneQuietButton("Not now", action: cancel).padding(.top, 6) }
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Palette.heroOn)
        .background(Palette.spotFood.ignoresSafeArea())
    }

    // MARK: The frame around each question

    private var page: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { question }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(step)
            Button(step == .day ? "Open Today" : "Next") { next() }
                .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
                .disabled(!canGoOn)
                .opacity(canGoOn ? 1 : 0.4)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
        }
        .background(Palette.bg.ignoresSafeArea())
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            roundButton("chevron.left", "Back", action: back)
            GeometryReader { geo in
                let done = CGFloat(position + 1) / CGFloat(steps.count)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.idle)
                    Capsule().fill(Palette.ink).frame(width: geo.size.width * done)
                }
            }
            .frame(height: 7)
            .accessibilityElement()
            .accessibilityLabel("Step \(position + 1) of \(steps.count)")
            if onCancel != nil {
                roundButton("xmark", "Close without saving", action: cancel)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.daily(size: 15, weight: .bold))
                .frame(width: 44, height: 44)
                .background(Palette.card, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var question: some View {
        switch step {
        case .welcome: EmptyView()
        case .train: trainPage
        case .extras: extrasPage
        case .commute: commutePage
        case .allow: allowPage
        case .day: dayPage
        }
    }

    private func heading(_ title: String, _ note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.daily(size: 32, weight: .bold))
                .tracking(-0.8)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let note { OneNote(note) }
        }
        .padding(.bottom, 4)
    }

    private func clockRow(_ title: String, _ clock: Clock, _ minutes: Binding<Int>) -> some View {
        OneSettingTimeRow(title: title, minutes: minutes, isOpen: openClock == clock) {
            withAnimation(.snappy) { openClock = openClock == clock ? nil : clock }
        }
    }

    // MARK: Training days

    @ViewBuilder
    private var trainPage: some View {
        heading("Which days\ndo you train?", "Daily lines your meals up around them. Change it any time.")
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { index in dayButton(index) }
        }
        if draft.trainingCount > 0 {
            OneCard {
                clockRow("Start at", .training, Binding(
                    get: { draft.trainTime },
                    set: { new in draft.setTrainTime(new) }
                ))
            }
        }
        HStack(spacing: 20) {
            DishPicture(name: "Salmon").frame(width: 150, height: 150)
            if let move = MoveLibrary.match("Goblet squat") {
                MoveFigureView(move: move).frame(width: 130, height: 150).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        Text(OneSetup.caption(workouts: draft.trainingCount, dinnerFits: draft.dinnerFits(by: latestDinner)))
            .font(.daily(size: 17, weight: .bold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
    }

    /// On a first run dinner moves to fit, until nine; after that it's the time you picked.
    private var latestDinner: Int { draft.saved == nil ? 21 * 60 : MySchedule.dinner.totalMinutes }

    private func dayButton(_ index: Int) -> some View {
        let on = draft.days[index].train != nil
        let name = OneSetup.weekdayNames[index]
        return Button {
            withAnimation(.snappy) { draft.toggleTraining(index) }
        } label: {
            Text(String(name.prefix(1)))
                .font(.daily(size: 16, weight: .bold))
                .foregroundStyle(on ? Palette.onAccent : Palette.muted)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(on ? Palette.gym : Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Extras

    @ViewBuilder
    private var extrasPage: some View {
        heading("Want anything\nelse in your day?", "Food and training are in. These are optional.")
        OneSetupChoice(title: "Getting to work", detail: "When to leave, and when you’re home", symbol: "bus",
                       color: Palette.commuteText, tint: Palette.commuteTint, isOn: draft.commute) { draft.commute.toggle() }
        OneSetupChoice(title: "My calendar", detail: "Shows what’s on now and the time left", symbol: "calendar",
                       color: Palette.general, tint: Palette.generalTint, isOn: draft.calendar) { draft.calendar.toggle() }
        OneSetupChoice(title: "A photo a day", detail: "Builds a journal on Month", symbol: "camera",
                       color: Palette.foodText, tint: Palette.foodTint, isOn: draft.photo) { draft.photo.toggle() }
        OneSetupChoice(title: "Water", detail: "One tap to log", symbol: "drop",
                       color: Palette.waterText, tint: Palette.waterTint, isOn: draft.water) { draft.water.toggle() }
    }

    // MARK: How you travel

    @ViewBuilder
    private var commutePage: some View {
        heading("How do you\nget to work?", "Pick every way you use.")
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                modeChip(.shuttle)
                modeChip(.train)
                modeChip(.bus)
            }
            HStack(spacing: 8) {
                modeChip(.drive)
                modeChip(.bike)
            }
        }
        OneCard {
            clockRow("Start work", .workStart, $draft.workStart)
            OneDivider()
            clockRow("Finish work", .workEnd, $draft.workEnd)
        }
        if !draft.modes.isEmpty {
            OneTitle("Your usual week")
            OneSetupWeek(draft: $draft)
        }
    }

    private func modeChip(_ mode: CommuteMode) -> some View {
        OneChip(mode == .bike ? "Bike or walk" : OneSetup.word(mode), isOn: draft.modes.contains(mode)) {
            withAnimation(.snappy) { draft.toggle(mode) }
        }
    }

    // MARK: What Daily can see

    @ViewBuilder
    private var allowPage: some View {
        heading(draft.calendar ? "Let Daily see\nwhat you turned on" : "Let Daily\nremind you", "Each one is optional, and it all stays on your iPhone.")
        if draft.calendar {
            OneSetupAllow(title: "Calendar", detail: "For what’s on now", symbol: "calendar",
                          color: Palette.general, tint: Palette.generalTint, access: calendar) { allowCalendar() }
        }
        if Health.isAvailable {
            OneSetupAllow(title: "Apple Health", detail: "For steps and sleep on Today", symbol: "figure.walk",
                          color: Palette.gymText, tint: Palette.gymTint, access: health) { allowHealth() }
        }
        OneSetupAllow(title: "Reminders", detail: reminderWords, symbol: "bell",
                      color: Palette.foodText, tint: Palette.foodTint, access: reminders) { allowReminders() }
        if (draft.calendar && calendar == .refused) || reminders == .refused {
            OneSettingRefused(text: "iPhone has one of these switched off for Daily. You can change that in the Settings app, now or later.")
        }
    }

    private var reminderWords: String {
        var words: [String] = []
        if draft.commute { words.append("when to leave") }
        words.append("your events")
        if draft.photo { words.append("your photo") }
        words.append("rest timers")
        let line = OneSettingsWords.list(words)
        return line.prefix(1).uppercased() + String(line.dropFirst())
    }

    private func readAccess() async {
        if CalendarSync.hasAccess { calendar = .on } else if CalendarSync.wasDenied { calendar = .refused }
        if Health.isEnabled { health = .on }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .denied: reminders = .refused
        case .authorized, .provisional:
            if UserDefaults.standard.bool(forKey: "remindersOn") { reminders = .on }
        default: break
        }
    }

    private func allowCalendar() {
        Task {
            let allowed = await CalendarSync.shared.requestAccess()
            calendar = allowed ? .on : .refused
            guard allowed else { return }
            // On now, so the finished day can show what's really in it.
            UserDefaults.standard.set(true, forKey: CalendarSync.showKey)
            CalendarSync.shared.changed()
        }
    }

    private func allowHealth() {
        Task {
            let allowed = await Health.requestAccess()
            health = allowed ? .on : .refused
            healthIsNew = allowed
        }
    }

    private func allowReminders() {
        Task {
            let allowed = await Reminders.requestPermission()
            reminders = allowed ? .on : .refused
        }
    }

    // MARK: The finished day

    @ViewBuilder
    private var dayPage: some View {
        let plan = OneSetup.plan(draft)
        let weekday = OneSetup.previewDay(plan.days)
        let lines: [OneSetup.Line] = self.lines(plan, weekday)
        heading("Here’s your " + OneSetup.weekdayNames[weekday])
        OneCard {
            ForEach(lines) { line in
                VStack(spacing: 0) {
                    if line.id != lines.first?.id { OneDivider() }
                    OneSetupLine(line: line)
                }
            }
        }
        OneNote("The times are a first guess. You can change any of them later.")
    }

    private func lines(_ plan: OneSetup.Plan, _ weekday: Int) -> [OneSetup.Line] {
        let steps: [RoutineStep] = plan.routines[plan.week[weekday]] ?? []
        let day = OneSetup.preview(steps, breakfast: MySchedule.breakfast.totalMinutes, lunch: MySchedule.lunch.totalMinutes,
                                   dinner: plan.dinner ?? MySchedule.dinner.totalMinutes)
        guard draft.calendar else { return day }
        let date = OneSetup.nextDate(on: weekday, from: Date())
        let events: [OneSetup.Line] = CalendarSync.shared.blocks(on: date).map { block in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: block.start)
            let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            return OneSetup.Line(id: block.id, time: minutes, title: block.title, detail: "From your calendar",
                                 kind: .event, symbol: "calendar")
        }
        return OneSetup.sorted(day + events)
    }

    private func finish() {
        OneSetup.apply(draft)
        let defaults = UserDefaults.standard
        defaults.set(draft.calendar && CalendarSync.hasAccess, forKey: CalendarSync.showKey)
        CalendarSync.shared.changed()
        if reminders == .on { defaults.set(true, forKey: "remindersOn") }
        if draft.photo != draft.photoWas { defaults.set(draft.photo && reminders == .on, forKey: CheckIn.onKey) }
        if healthIsNew {
            defaults.set(true, forKey: Health.enabledKey)
            defaults.set(true, forKey: OneThing.stepsKey)
            defaults.set(true, forKey: OneThing.sleepKey)
        }
        Pref.bump()
        Task { await CheckIn.updateReminder() }
        onDone()
    }
}
#endif
