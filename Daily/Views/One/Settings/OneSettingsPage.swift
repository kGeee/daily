#if os(iOS)
import SwiftUI
import SwiftData
import EventKit

/// Settings, from the gear on Food and Train.
struct OneSettingsPage: View {
    @AppStorage(Pref.revision) private var revision = 0
    @AppStorage(OneSetup.patternKey) private var pattern = MySchedule.defaultPattern
    @AppStorage(Pref.wake) private var wake = Pref.wakeDefault
    @AppStorage(Pref.bedtime) private var bedtime = Pref.bedtimeDefault
    @AppStorage(Pref.proteinGoal) private var protein = Pref.proteinGoalDefault
    @AppStorage(Pref.calorieGoal) private var calories = Pref.calorieGoalDefault
    @AppStorage(OneThing.waterKey) private var showWater = false
    @AppStorage(OneThing.caloriesKey) private var showCalories = false
    @AppStorage(OneThing.nowKey) private var showNow = true
    @AppStorage(OneThing.stepsKey) private var showSteps = false
    @AppStorage(OneThing.sleepKey) private var showSleep = false
    @AppStorage(OneThing.photoKey) private var showPhoto = false
    @AppStorage(OneThing.commuteKey) private var showCommute = true
    @AppStorage(CalendarSync.showKey) private var calendarShow = false
    @AppStorage(CalendarSync.hiddenKey) private var calendarHidden = ""
    @AppStorage(Health.enabledKey) private var healthOn = false
    @AppStorage(Health.saveWorkoutsKey) private var saveWorkouts = false
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage(CheckIn.onKey) private var checkInOn = false
    @State private var showExtras = false

    var body: some View {
        // The week lives outside these switches; reading this redraws the lines when it changes.
        let _ = revision
        OnePage("Settings", spacing: 12) {
            dayCard(OneSetup.read(pattern: pattern))
            appsCard
            OneCard {
                link("Your data", "iCloud, backup and privacy", "lock") { OneDataPage() }
            }
            OneCard {
                link("More", "Workouts, maps, AI and help", "ellipsis") { OneMorePage() }
            }
        }
        .sheet(isPresented: $showExtras) { OneExtrasSheet() }
    }

    private func dayCard(_ week: OneSetup.Saved) -> some View {
        OneCard {
            Button { showExtras = true } label: {
                OneRow("What shows on Today", detail: todayLine, symbol: "clock")
            }
            .buttonStyle(.plain)
            OneDivider()
            link("Your day", dayLine, "sun.max") { OneDayTimesPage() }
            OneDivider()
            link("Food goals", "\(protein) g of protein, \(calories.formatted()) calories", "fork.knife") { OneFoodGoalsPage() }
            OneDivider()
            link("Training days", OneSettingsWords.training(week.trainingDays), "dumbbell") { OneTrainingDaysPage() }
            OneDivider()
            link("Commute", OneSettingsWords.commute(week.days), "bus") { OneCommuteSettingsPage() }
        }
    }

    private var appsCard: some View {
        OneCard {
            link("Calendars", calendarLine, "calendar") { OneCalendarsPage() }
            OneDivider()
            link("Apple Health", healthLine, "figure.walk") { OneHealthPage() }
            OneDivider()
            link("Reminders", OneSettingsWords.reminders(on: (remindersOn ? 1 : 0) + (checkInOn ? 1 : 0)), "bell") {
                OneRemindersPage()
            }
        }
    }

    private func link<Page: View>(_ title: String, _ detail: String, _ symbol: String,
                                  @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink {
            page()
        } label: {
            OneRow(title, detail: detail, symbol: symbol)
        }
        .buttonStyle(.plain)
    }

    // MARK: The quiet lines

    private var todayLine: String {
        var on: [String] = []
        if showWater { on.append("Water") }
        if showCalories { on.append("Calories") }
        if showNow { on.append("What’s on now") }
        if showSteps { on.append("Steps") }
        if showSleep { on.append("Sleep") }
        if showPhoto { on.append("Daily photo") }
        if showCommute { on.append("Commute") }
        return OneSettingsWords.today(on)
    }

    private var dayLine: String {
        "Up at " + ClockTime(minutes: wake).label + ", bed at " + ClockTime(minutes: bedtime).label
    }

    private var calendarLine: String {
        // Calendars changed in the Calendar app redraw this too.
        _ = CalendarSync.shared.revision
        guard calendarShow, CalendarSync.hasAccess else { return "Off" }
        let hidden = Set(calendarHidden.split(separator: ",").map(String.init))
        let shown = CalendarSync.shared.calendars().filter { !hidden.contains($0.calendarIdentifier) }
        return OneSettingsWords.calendars(showing: true, count: shown.count)
    }

    private var healthLine: String {
        var on: [String] = []
        if healthOn { on.append("Steps and sleep") }
        if saveWorkouts { on.append("Workouts") }
        return on.isEmpty ? "Off" : OneSettingsWords.today(on)
    }
}

/// Settings most people set once, and the way back to the older look.
struct OneMorePage: View {
    @AppStorage(OneThing.onKey) private var oneThing = true
    @AppStorage(MapsApp.prefKey) private var mapsApp = MapsApp.apple.rawValue
    @State private var askOlder = false
    @State private var showSetup = false

    private var older: Binding<Bool> {
        Binding(get: { askOlder || !oneThing }, set: { on in askOlder = on })
    }

    var body: some View {
        OnePage("More", spacing: 12) {
            pagesCard
            lookCard
            links
        }
        .fullScreenCover(isPresented: $showSetup) {
            OneSetupView(onDone: { showSetup = false }, onCancel: { showSetup = false })
        }
        .confirmationDialog("Go back to the older look?", isPresented: $askOlder, titleVisibility: .visible) {
            Button("Use the older look") { oneThing = false }
            Button("Keep this one", role: .cancel) {}
        } message: {
            Text("Everything you’ve saved stays. To switch back, open Settings, then New look.")
        }
    }

    private var pagesCard: some View {
        OneCard {
            NavigationLink { OneWorkoutSettingsPage() } label: {
                OneRow("Workouts", detail: "Rest, bar and body weight", symbol: "dumbbell")
            }
            .buttonStyle(.plain)
            OneDivider()
            NavigationLink { MapsSettingsPage().oneBar(.paper) } label: {
                OneRow("Maps and ratings", detail: "Opens in " + (MapsApp(rawValue: mapsApp) ?? .apple).title, symbol: "map")
            }
            .buttonStyle(.plain)
            if AIOffer.isShown {
                OneDivider()
                NavigationLink { AISettingsPage().oneBar(.paper) } label: {
                    OneRow("AI and Daily Pro", detail: aiLine, symbol: "sparkles")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var lookCard: some View {
        OneCard {
            Button { showSetup = true } label: {
                OneRow("Set up my day again", detail: "Your week stays as it is until you finish", symbol: "arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            OneDivider()
            OneSwitch("Use the older look", detail: "The tabs and pages from before", isOn: older)
        }
    }

    private var links: some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                legal("Help", Legal.support)
                legal("Privacy", Legal.privacy)
                legal("Terms", Legal.terms)
            }
            Text("Daily, version " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                .font(.daily(size: 13))
                .foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func legal(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            Text(title)
                .font(.daily(size: 15, weight: .bold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private var aiLine: String {
        if Pro.isActive { return "Daily Pro" }
        guard BuildChannel.current.allowsOwnKey else { return "Not subscribed" }
        return SettingsSummary.keyStatus(Keychain.read() ?? "", testerKey: AIKey.tester != nil)
    }
}
#endif
