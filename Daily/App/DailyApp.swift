import SwiftUI
import SwiftData

#if os(iOS)
@main
struct DailyApp: App {
    init() {
        AppFont.register()
        #if DEBUG && targetEnvironment(simulator)
        DemoMode.prepare()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .font(.daily(.body))
        }
        .modelContainer(DataStore.shared)
    }
}
#endif

/// The iPhone app: the One thing look (`OneRoot`), or the older tabs when it's turned off in Settings,
/// plus everything that runs in the background.
struct RootView: View {
    @AppStorage(OneThing.onKey) private var oneThing = true

    var body: some View {
        Group {
            #if os(iOS)
            if oneThing { OneRoot() } else { TabsRoot() }
            #else
            TabsRoot()
            #endif
        }
        .modifier(AppLifecycle())
        .aiGate()
    }
}

/// The older look: the tabs you picked (Settings → Tab bar) with the + in the middle.
struct TabsRoot: View {
    enum RootTab: Hashable {
        case page(AppTab)
        case add
    }

    @AppStorage(AppTab.key) private var tabsRaw = ""
    @State private var selected: RootTab = .page(.today)
    @State private var lastPage: AppTab = .today
    @State private var showAdd = false

    var body: some View {
        let tabs = AppTab.parse(tabsRaw)
        let left = Array(tabs.prefix(AppTab.leftCount(tabs.count)))
        let right = Array(tabs.dropFirst(left.count))
        TabView(selection: $selected) {
            ForEach(left) { tab in pageTab(tab) }
            // Not a real page: picking it opens the Add sheet and stays on the tab you were on.
            Color.clear
                .tabItem { Label("Add", systemImage: "plus.circle.fill") }
                .tag(RootTab.add)
            ForEach(right) { tab in pageTab(tab) }
        }
        .onChange(of: selected) { _, new in
            switch new {
            case .add:
                selected = .page(lastPage)
                showAdd = true
            case .page(let tab):
                lastPage = tab
            }
        }
        .onAppear { keepSelectionValid(tabs) }
        .onChange(of: tabsRaw) { _, _ in keepSelectionValid(AppTab.parse(tabsRaw)) }
        .modifier(AddSheetHost(isPresented: $showAdd, tab: lastPage, tabs: tabs,
                               onSwitch: { selected = .page($0) }))
        .tint(Palette.ink)
        .environment(\.openTab) { tab in
            guard tabs.contains(tab) else { return false }
            selected = .page(tab)
            return true
        }
    }

    private func pageTab(_ tab: AppTab) -> some View {
        page(for: tab)
            .tabItem { Label(tab.title, systemImage: tab.symbol) }
            .tag(RootTab.page(tab))
    }

    /// If the tab you were on was taken off the bar, go to the first one.
    private func keepSelectionValid(_ tabs: [AppTab]) {
        guard !tabs.contains(lastPage), let first = tabs.first else { return }
        lastPage = first
        selected = .page(first)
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
        case .week: WeekView()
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
    @AppStorage(OneThing.onKey) private var oneThing = true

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
        let m = plans.map { $0.dayKey + $0.slotRaw + $0.title }.sorted().joined(separator: ",")
        return "\(reminderKey)|\(w)|\(f)|\(c)|\(m)|\(k)|\(calendarShow)|\(CalendarSync.shared.revision)"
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
                // After "Erase everything", start over instead of showing the sample week.
                if Setup.needsSetup() { showSetup = true }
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
        .fullScreenSheet(isPresented: $showSetup) { setup }
    }

    @ViewBuilder
    private var setup: some View {
        #if os(iOS)
        if oneThing {
            OneSetupView(onDone: finishSetup)
        } else {
            SetupView(onFinish: finishSetup)
        }
        #else
        SetupView(onFinish: finishSetup)
        #endif
    }

    private func finishSetup() {
        UserDefaults.standard.set(true, forKey: Setup.doneKey)
        showSetup = false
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
