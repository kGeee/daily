import SwiftUI
import SwiftData

#if os(iOS)
@main
struct DailyApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(DataStore.shared)
    }
}
#endif

/// The iPhone app: the tabs you picked (Settings → Tab bar), plus everything that runs in the background.
struct RootView: View {
    @AppStorage(AppTab.key) private var tabsRaw = ""
    @State private var selected: AppTab = .today
    @Query(filter: #Predicate<WorkoutSession> { $0.finishedAt == nil }) private var openWorkouts: [WorkoutSession]

    var body: some View {
        let tabs = AppTab.parse(tabsRaw)
        TabView(selection: $selected) {
            ForEach(tabs) { tab in
                page(for: tab)
                    // The + is on every tab, except over a workout in progress (its own buttons sit there).
                    .modifier(AddButtonHost(tab: tab, tabs: tabs, onSwitch: { selected = $0 },
                                            visible: !(tab == .gym && !openWorkouts.isEmpty)))
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .tint(Palette.commute)
        .modifier(AppLifecycle())
    }

    @ViewBuilder
    private func page(for tab: AppTab) -> some View {
        switch tab {
        case .today: TodayView()
        case .commute: CommuteView()
        case .gym: GymView()
        case .food: FoodView()
        case .recipes: RecipesPage()
        case .restaurants: RestaurantsPage()
        case .journal: JournalView()
        case .month: MonthView()
        case .focus: FocusView()
        }
    }
}

/// Work shared by the iPhone and Mac windows: merging widget taps, keeping widgets, reminders and the
/// Lock Screen up to date, cleaning sync duplicates, shared imports, and first-run setup.
struct AppLifecycle: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @Query private var overrides: [DayTypeOverride]
    @Query private var events: [CustomEvent]
    @Query private var food: [FoodEntry]
    @Query private var water: [WaterEntry]
    @Query private var plans: [MealPlan]
    @Query private var checks: [BlockCheck]
    @State private var pendingImport: SharedStore.PendingImport?
    @State private var pendingInvite: EventEditor.ImportLink?
    @State private var addingEvent = false
    @State private var showSetup = Setup.needsSetup()
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage(Pref.revision) private var revision = 0
    @AppStorage(CalendarSync.pushKey) private var calendarPush = false
    @AppStorage(CalendarSync.showKey) private var calendarShow = false

    /// Changes whenever anything that affects reminders changes.
    private var reminderKey: String {
        let o = overrides.map { $0.dayKey + $0.typeRaw }.sorted().joined(separator: ",")
        let e = events.map { "\($0.id)\($0.start.timeIntervalSince1970)\($0.repeatRaw)\($0.remind)\($0.title)" }
            .sorted().joined(separator: ",")
        return "\(remindersOn)|\(revision)|\(pattern)|\(o)|\(e)"
    }

    /// Changes whenever anything the widgets show changes.
    private var widgetKey: String {
        let w = water.reduce(0) { $0 + $1.ounces }
        let f = food.count
        let c = food.compactMap { $0.calories }.reduce(0, +)
        let k = checks.count
        return "\(reminderKey)|\(w)|\(f)|\(c)|\(plans.count)|\(k)|\(calendarShow)|\(CalendarSync.shared.revision)"
    }

    /// Changes whenever anything written to your calendar changes.
    private var calendarKey: String {
        guard calendarPush else { return "off" }
        return events.map { $0.id.uuidString + CalendarPush.signature(of: $0) }.sorted().joined(separator: ",")
    }

    func body(content: Content) -> some View {
        content
        .task {
            appBecameActive()
            await refreshReminders()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                appBecameActive()
                Task { await refreshReminders() }
            } else if phase == .background {
                refreshWidgets()
            }
        }
        .onChange(of: reminderKey) { _, _ in
            Task { await refreshReminders() }
        }
        .onChange(of: widgetKey) { _, _ in
            refreshWidgets()
        }
        .onChange(of: calendarKey) { _, _ in
            CalendarSync.shared.push(events)
        }
        .sheet(item: $pendingImport) { item in
            ImportRecipeView(link: item.link, text: item.text, autoRun: true)
        }
        .sheet(item: $pendingInvite) { item in
            ImportEventSheet(link: item.url, text: item.text)
        }
        .sheet(isPresented: $addingEvent) {
            EventEditor(event: nil, defaultDay: Date())
        }
        .fullScreenSheet(isPresented: $showSetup) {
            SetupView {
                UserDefaults.standard.set(true, forKey: Setup.doneKey)
                showSetup = false
            }
        }
    }

    private func appBecameActive() {
        WidgetSync.mergePendingWater(into: context)
        WidgetSync.mergePendingChecks(into: context, existing: checks)
        FocusController.settle(context: context)
        Dedupe.run(in: context)
        if SharedStore.takeAddEventRequest() { addingEvent = true }
        if pendingImport == nil, pendingInvite == nil, let next = SharedStore.takePendingImports().last {
            // Invites (Partiful, Luma…) become events; anything else goes to the recipe importer.
            let link = next.link.isEmpty ? EventImporter.firstLink(in: next.text) ?? "" : next.link
            if EventImporter.isEventLink(link) {
                pendingInvite = EventEditor.ImportLink(url: link, text: next.text)
            } else {
                pendingImport = next
            }
        }
        refreshWidgets()
        CalendarSync.shared.push(events)
        Task { await WidgetSync.endFinishedCountdowns() }
        Task { await CheckIn.updateReminder() }
    }

    private func refreshWidgets() {
        WidgetSync.update(planner: DayPlanner(pattern: pattern, overrides: overrides),
                          food: food, water: water, plans: plans, checks: checks, events: events)
    }

    private func refreshReminders() async {
        await Reminders.reschedule(enabled: remindersOn,
                                   planner: DayPlanner(pattern: pattern, overrides: overrides),
                                   events: events)
    }
}
