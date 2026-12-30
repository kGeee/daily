import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import EventKit

/// Short summaries shown on the Settings tiles.
enum SettingsSummary {
    /// 420 → "7:00 AM", 1410 → "11:30 PM".
    static func clock(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        let hour24 = m / 60
        let hour = hour24 % 12 == 0 ? 12 : hour24 % 12
        return String(format: "%d:%02d %@", hour, m % 60, hour24 < 12 ? "AM" : "PM")
    }

    /// "shuttle,gym,gym,shuttle,caltrain" → "5 workdays · 2 days off".
    static func week(_ pattern: String) -> String {
        let parts = pattern.split(separator: ",", omittingEmptySubsequences: false).prefix(7)
        let busy = parts.filter { !$0.isEmpty && $0 != "off" }.count
        let off = 7 - busy
        let workdays = busy == 1 ? "1 workday" : "\(busy) workdays"
        return workdays + " · " + (off == 1 ? "1 day off" : "\(off) days off")
    }

    static func calendars(show: Bool, push: Bool) -> String {
        switch (show, push) {
        case (true, true): return "Showing events\nDaily events added"
        case (true, false): return "Showing your events"
        case (false, true): return "Daily events added"
        case (false, false): return "Off"
        }
    }

    static func keyStatus(_ key: String, testerKey: Bool = false) -> String {
        if !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Key added" }
        return testerKey ? "Tester key" : "Not added"
    }
}

/// Settings: a header card and a grid of tiles, each opening its own page.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @AppStorage(Pref.revision) private var revision = 0

    @AppStorage(Pref.wake) private var wake = Pref.wakeDefault
    @AppStorage(Pref.bedtime) private var bedtime = Pref.bedtimeDefault
    @AppStorage(Pref.waterGoal) private var waterGoal = Pref.waterGoalDefault
    @AppStorage(Pref.calorieGoal) private var calorieGoal = Pref.calorieGoalDefault
    @AppStorage(Pref.proteinGoal) private var proteinGoal = Pref.proteinGoalDefault
    @AppStorage(CheckIn.onKey) private var checkInOn = false
    @AppStorage(CheckIn.timeKey) private var checkInTime = CheckIn.defaultTime
    @AppStorage(MapsApp.prefKey) private var mapsApp = MapsApp.apple.rawValue
    @AppStorage(AppTab.key) private var tabsRaw = ""
    @AppStorage(OneThing.onKey) private var oneThing = true
    @AppStorage("weekPattern") private var pattern = MySchedule.defaultPattern
    @AppStorage(Health.enabledKey) private var healthOn = false
    @AppStorage(Health.stepGoalKey) private var stepGoal = Health.stepGoalDefault
    @AppStorage(CalendarSync.showKey) private var calendarShow = false
    @AppStorage(CalendarSync.pushKey) private var calendarPush = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerCard
                    LazyVGrid(columns: columns, spacing: 12) {
                        Group {
                            #if os(iOS)
                            tile("Today", symbol: "clock.fill", tint: Palette.commute,
                                 detail: oneThing ? "One thing at a time" : "Your day in one list") {
                                TodaySettingsPage()
                            }
                            #endif
                            tile("Your day", symbol: "sunrise.fill", tint: Palette.sleep,
                                 detail: "Wake " + SettingsSummary.clock(wake) + "\nBed " + SettingsSummary.clock(bedtime)) {
                                DaySettingsPage()
                            }
                        }
                        tile("Commute", symbol: "tram.fill", tint: Palette.commute,
                             detail: "Routines, trains and reminders") {
                            CommuteSettingsView(embedded: true)
                        }
                        tile("Calendars", symbol: "calendar", tint: Palette.general,
                             detail: SettingsSummary.calendars(show: calendarShow, push: calendarPush)) {
                            CalendarSettingsPage()
                        }
                        tile("Goals", symbol: "target", tint: Palette.food,
                             detail: "\(waterGoal) oz · \(calorieGoal.formatted()) cal\n\(proteinGoal)g protein") {
                            GoalsSettingsPage()
                        }
                        tile("Gym", symbol: "dumbbell.fill", tint: Palette.gym,
                             detail: "Body weight, rest timer") {
                            GymSettingsPage()
                        }
                        #if os(iOS)
                        tile("Health", symbol: "heart.fill", tint: Palette.danger,
                             detail: healthOn ? "Steps & sleep · goal \(stepGoal.formatted())" : "Off") {
                            HealthSettingsPage()
                        }
                        #endif
                        tile("Journal", symbol: "camera.fill", tint: Palette.focus,
                             detail: checkInOn ? "Reminder at " + SettingsSummary.clock(checkInTime) : "Reminder off") {
                            JournalSettingsPage()
                        }
                        tile("Maps & ratings", symbol: "map.fill", tint: Palette.water,
                             detail: "Opens in " + (MapsApp(rawValue: mapsApp)?.title ?? "Apple Maps")) {
                            MapsSettingsPage()
                        }
                        tile("AI", symbol: "sparkles", tint: Palette.general,
                             detail: Pro.isActive ? "Daily Pro" : BuildChannel.current.allowsOwnKey
                                ? SettingsSummary.keyStatus(Keychain.read() ?? "", testerKey: AIKey.tester != nil) : "Not subscribed") {
                            AISettingsPage()
                        }
                        #if os(iOS)
                        tile("Tab bar", symbol: "square.grid.2x2.fill", tint: Palette.commute,
                             detail: AppTab.parse(tabsRaw).map(\.title).joined(separator: ", ")) {
                            TabBarSettingsPage()
                        }
                        #endif
                    }
                    wideTile("iCloud & backup", symbol: "icloud.fill", tint: Palette.water, detail: syncLine) {
                        DataSettingsPage()
                    }
                    HStack(spacing: 18) {
                        Link("Help", destination: Legal.support)
                        Link("Privacy", destination: Legal.privacy)
                        Link("Terms", destination: Legal.terms)
                    }
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.commuteText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    Text("Daily · version " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.faint)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                }
                .padding(16)
            }
            .background(Palette.bg.ignoresSafeArea())
            .toolbar {
                if isPresented {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .onDisappear { revision += 1 }
    }

    private var syncLine: String {
        switch DataStore.mode {
        case .iCloud: return "Syncing with iCloud · backups"
        case .local(let reason): return reason + " · backups"
        }
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "gearshape.fill")
                .font(.daily(size: 24, weight: .semibold))
                .foregroundStyle(Palette.heroOn)
                .frame(width: 56, height: 56)
                .background(Palette.heroOn.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Settings")
                    .font(.daily(size: 28, weight: .heavy))
                    .foregroundStyle(Palette.heroOn)
                Text(SettingsSummary.week(pattern))
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.heroOn.opacity(0.85))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Palette.heroCommute, Palette.heroGeneral], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.top, 8)
    }

    private func tile<Page: View>(_ title: String, symbol: String, tint: Color, detail: String,
                                  @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink {
            page()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .font(.daily(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.14), in: Circle())
                Spacer(minLength: 0)
                Text(title)
                    .font(.daily(.headline))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func wideTile<Page: View>(_ title: String, symbol: String, tint: Color, detail: String,
                                      @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink {
            page()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.daily(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.daily(.headline)).foregroundStyle(Palette.ink)
                    Text(detail).font(.daily(.caption)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.daily(.caption).weight(.bold)).foregroundStyle(Palette.faint)
            }
            .padding(14)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Pages

/// Shared look for the settings pages: the app's background and card colors instead of grouped gray.
private struct SettingsPage<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .font(.daily(size: 20, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 46, height: 46)
                        .background(tint.opacity(0.14), in: Circle())
                    Text(title)
                        .font(.daily(size: 26, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
            }
            content()
                .listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.bg.ignoresSafeArea())
        .tint(tint)
        .inlineNavigationTitle()
    }
}

struct DaySettingsPage: View {
    @AppStorage(Pref.wake) private var wake = Pref.wakeDefault
    @AppStorage(Pref.workStart) private var workStart = Pref.workStartDefault
    @AppStorage(Pref.lunch) private var lunch = Pref.lunchDefault
    @AppStorage(Pref.dinner) private var dinner = Pref.dinnerDefault
    @AppStorage(Pref.windDown) private var windDown = Pref.windDownDefault
    @AppStorage(Pref.bedtime) private var bedtime = Pref.bedtimeDefault
    @AppStorage(Pref.prepStart) private var prepStart = Pref.prepStartDefault
    @AppStorage(Pref.prepEnd) private var prepEnd = Pref.prepEndDefault
    @State private var showSetup = false

    var body: some View {
        SettingsPage(title: "Your day", symbol: "sunrise.fill", tint: Palette.sleep) {
            Section("Times") {
                TimeField(title: "Wake up", minutes: $wake)
                TimeField(title: "Start work", minutes: $workStart)
                TimeField(title: "Lunch", minutes: $lunch)
                TimeField(title: "Dinner", minutes: $dinner)
                TimeField(title: "Wind down", minutes: $windDown)
                TimeField(title: "Bedtime", minutes: $bedtime)
            }
            Section("Sunday meal prep") {
                TimeField(title: "Start", minutes: $prepStart)
                TimeField(title: "End", minutes: $prepEnd)
            }
            Section {
                Button {
                    showSetup = true
                } label: {
                    Label("Set up my days again", systemImage: "wand.and.stars")
                }
            } footer: {
                Text("Walks you through your commute, gym days and the week again.")
            }
        }
        .fullScreenSheet(isPresented: $showSetup) {
            SetupView { showSetup = false }
        }
    }
}

#if os(iOS)
/// Settings → Today.
struct TodaySettingsPage: View {
    @AppStorage(OneThing.onKey) private var oneThing = true
    @AppStorage(OneThing.commuteKey) private var commute = true
    @AppStorage(OneThing.waterKey) private var water = false

    var body: some View {
        SettingsPage(title: "Today", symbol: "clock.fill", tint: Palette.commute) {
            Section {
                Toggle("One thing at a time", isOn: $oneThing)
            } footer: {
                Text("The next meal, workout, ride or meeting fills the page. Off shows the whole day in one list.")
            }
            if oneThing {
                Section("What shows on Today") {
                    Toggle("Commute", isOn: $commute)
                    Toggle("Water", isOn: $water)
                }
            }
        }
    }
}
#endif

struct GoalsSettingsPage: View {
    @AppStorage(Pref.waterGoal) private var waterGoal = Pref.waterGoalDefault
    @AppStorage(Pref.calorieGoal) private var calorieGoal = Pref.calorieGoalDefault
    @AppStorage(Pref.proteinGoal) private var proteinGoal = Pref.proteinGoalDefault
    @AppStorage(Pref.eatOutGoal) private var eatOutGoal = Pref.eatOutGoalDefault

    var body: some View {
        SettingsPage(title: "Goals", symbol: "target", tint: Palette.food) {
            Section {
                stepper("Water", value: $waterGoal, in: 32...200, step: 8, label: "\(waterGoal) oz")
                stepper("Calories", value: $calorieGoal, in: 1200...4500, step: 50, label: calorieGoal.formatted())
                stepper("Protein", value: $proteinGoal, in: 40...300, step: 5, label: "\(proteinGoal) g")
                stepper("Eat out at most", value: $eatOutGoal, in: 0...14, step: 1, label: "\(eatOutGoal)× / week")
            } footer: {
                Text("These set your day score on Today and shape the Sunday recap.")
            }
        }
    }

    private func stepper(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>, step: Int, label: String) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(label).foregroundStyle(Palette.muted)
            }
        }
    }
}

struct GymSettingsPage: View {
    @AppStorage(Burn.weightKey) private var bodyWeight: Double = 0
    @AppStorage("pref.restSeconds") private var restSeconds = 90

    var body: some View {
        SettingsPage(title: "Gym", symbol: "dumbbell.fill", tint: Palette.gym) {
            Section {
                HStack {
                    Text("Body weight")
                    Spacer()
                    TextField("lb", value: $bodyWeight, format: .number)
                        .platformKeyboard(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                    Text("lb").foregroundStyle(Palette.muted)
                }
                Stepper(value: $restSeconds, in: 30...300, step: 15) {
                    HStack {
                        Text("Rest between sets")
                        Spacer()
                        Text("\(restSeconds)s").foregroundStyle(Palette.muted)
                    }
                }
            } footer: {
                Text("Body weight is used for calories burned.")
            }
        }
    }
}

struct JournalSettingsPage: View {
    @AppStorage(CheckIn.onKey) private var checkInOn = false
    @AppStorage(CheckIn.timeKey) private var checkInTime = CheckIn.defaultTime

    var body: some View {
        SettingsPage(title: "Journal", symbol: "camera.fill", tint: Palette.focus) {
            Section {
                Toggle("Midday check-in reminder", isOn: Binding(
                    get: { checkInOn },
                    set: { on in
                        if on {
                            Task {
                                checkInOn = await Reminders.requestPermission()
                                await CheckIn.updateReminder()
                            }
                        } else {
                            checkInOn = false
                            Task { await CheckIn.updateReminder() }
                        }
                    }
                ))
                if checkInOn {
                    TimeField(title: "Remind me at", minutes: $checkInTime)
                        .onChange(of: checkInTime) { _, _ in Task { await CheckIn.updateReminder() } }
                }
            } footer: {
                Text("A daily nudge to snap a photo or short clip of how the day is going. The check-in card also shows on Today around then.")
            }
        }
    }
}

struct CalendarSettingsPage: View {
    @Query private var events: [CustomEvent]
    @AppStorage(CalendarSync.showKey) private var show = false
    @AppStorage(CalendarSync.pushKey) private var push = false
    @AppStorage(CalendarSync.hiddenKey) private var hiddenRaw = ""
    @State private var denied = CalendarSync.wasDenied

    var body: some View {
        SettingsPage(title: "Calendars", symbol: "calendar", tint: Palette.general) {
            Section {
                Toggle("Show my calendar on the timeline", isOn: Binding(
                    get: { show },
                    set: { on in
                        if on {
                            Task {
                                let ok = await CalendarSync.shared.requestAccess()
                                show = ok
                                denied = !ok
                            }
                        } else {
                            show = false
                            CalendarSync.shared.changed()
                        }
                    }
                ))
                Toggle("Add Daily's events to my calendar", isOn: Binding(
                    get: { push },
                    set: { on in
                        if on {
                            Task {
                                let ok = CalendarSync.hasAccess ? true : await CalendarSync.shared.requestAccess()
                                push = ok
                                denied = !ok
                                if ok { CalendarSync.shared.push(events) }
                            }
                        } else {
                            push = false
                            CalendarSync.shared.removeDailyCalendar()
                        }
                    }
                ))
            } footer: {
                Text("Uses the calendars on this \(Platform.isMac ? "Mac" : "iPhone"), including Google or Outlook accounts added in Settings → Calendar → Accounts. Calendar events show on Today, in widgets and the Lock Screen, and voice planning works around them. Daily's own events go into a calendar called \"Daily\" and stay in step when you edit or delete them; turning this off removes that calendar.")
            }

            if denied {
                Section {
                    Text("Calendar access is off for Daily. Turn it on in the Settings app → Privacy & Security → Calendars → Daily.")
                        .foregroundStyle(Palette.muted)
                }
            }

            if show && CalendarSync.hasAccess {
                let hidden = Set(hiddenRaw.split(separator: ",").map(String.init))
                Section {
                    ForEach(CalendarSync.shared.calendars(), id: \.calendarIdentifier) { calendar in
                        Toggle(isOn: Binding(
                            get: { !hidden.contains(calendar.calendarIdentifier) },
                            set: { CalendarSync.setHidden(calendar.calendarIdentifier, !$0) }
                        )) {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(Color(cgColor: calendar.cgColor))
                                    .frame(width: 10, height: 10)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(calendar.title)
                                    Text(calendar.source.title)
                                        .font(.daily(.caption))
                                        .foregroundStyle(Palette.muted)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Show events from")
                }
            }
        }
    }
}

struct AISettingsPage: View {
    @State private var apiKey = Keychain.read() ?? ""
    @AppStorage(AIConsent.key) private var consent = false
    @State private var store = Store.shared
    @State private var showPaywall = false

    var body: some View {
        SettingsPage(title: "AI", symbol: "sparkles", tint: Palette.general) {
            Section {
                HStack {
                    Text("Daily Pro")
                    Spacer()
                    Text(store.isPro ? "Active" : "Not subscribed").foregroundStyle(Palette.muted)
                }
                if store.isPro {
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                        Link("Manage subscription", destination: url)
                    }
                } else {
                    Button("See Daily Pro") { showPaywall = true }
                }
                Button("Restore purchases") { Task { await store.restore() } }
                if let message = store.message {
                    Text(message).font(.daily(.footnote)).foregroundStyle(Palette.muted)
                }
            } footer: {
                Text("Pro unlocks the AI features: the gym coach, meal estimates from photos, planning by voice, fridge ideas and meal plans.")
            }
            Section {
                Toggle("Use AI features", isOn: $consent)
            } footer: {
                Text("Sends only what you ask about (a meal, a recipe, an invite, your words) to Claude Haiku, an AI model made by Anthropic. Apple Health data, contacts and location are never sent. Turn off to stop all AI requests.")
            }
            if BuildChannel.current.allowsOwnKey {
                Section {
                    SecureField("Anthropic API key", text: $apiKey)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                        .onChange(of: apiKey) { _, newValue in Keychain.save(newValue) }
                    if let url = URL(string: "https://console.anthropic.com/settings/keys") {
                        Link("Get a key", destination: url)
                    }
                } header: {
                    Text("Your own Anthropic key")
                } footer: {
                    if AIKey.tester != nil {
                        Text("This test build includes a shared key, so AI features work without adding your own. Add your own key to use your account instead.")
                    } else {
                        Text("Optional. With your own key, AI features work without Pro and are billed to your Anthropic account. Stored in your Keychain and sent only to Anthropic.")
                    }
                }
            }
        }
        .fullScreenSheet(isPresented: $showPaywall) {
            PaywallView(onClose: { showPaywall = false }, onPurchased: { showPaywall = false })
        }
        .task { await store.refresh() }
    }
}

struct MapsSettingsPage: View {
    @State private var yelpKey = Keychain.read(PlaceSearch.yelpAccount) ?? ""
    @State private var googleKey = Keychain.read(PlaceSearch.googleAccount) ?? ""
    @AppStorage(MapsApp.prefKey) private var mapsApp = MapsApp.apple.rawValue
    @AppStorage(MapsApp.searchKey) private var placeSearch = MapsApp.apple.rawValue

    var body: some View {
        SettingsPage(title: "Maps & ratings", symbol: "map.fill", tint: Palette.water) {
            Section {
                Picker("Open places in", selection: $mapsApp) {
                    ForEach(MapsApp.allCases) { app in Text(app.title).tag(app.rawValue) }
                }
                Picker("Search with", selection: $placeSearch) {
                    Text("Apple Maps").tag(MapsApp.apple.rawValue)
                    Text("Google").tag(MapsApp.google.rawValue)
                }
            }
            Section {
                SecureField("Google Places API key", text: $googleKey)
                    .noAutocapitalization()
                    .autocorrectionDisabled()
                    .onChange(of: googleKey) { _, newValue in Keychain.save(newValue, account: PlaceSearch.googleAccount) }
                SecureField("Yelp API key", text: $yelpKey)
                    .noAutocapitalization()
                    .autocorrectionDisabled()
                    .onChange(of: yelpKey) { _, newValue in Keychain.save(newValue, account: PlaceSearch.yelpAccount) }
                if let url = URL(string: "https://developers.google.com/maps/documentation/places/web-service/get-api-key") {
                    Link("Get a Google Places key", destination: url)
                }
                if let url = URL(string: "https://www.yelp.com/developers/v3/manage_app") {
                    Link("Get a Yelp key", destination: url)
                }
            } header: {
                Text("Ratings (optional)")
            } footer: {
                Text("Search uses Apple Maps for free. A Google key adds Google stars (billed past Google's free monthly allowance); a Yelp key adds Yelp stars (paid after a trial).")
            }
        }
    }
}

#if os(iOS)
struct HealthSettingsPage: View {
    @AppStorage(Health.enabledKey) private var healthOn = false
    @AppStorage(Health.stepGoalKey) private var stepGoal = Health.stepGoalDefault
    @AppStorage(Health.saveWorkoutsKey) private var saveWorkouts = false

    var body: some View {
        SettingsPage(title: "Health", symbol: "heart.fill", tint: Palette.danger) {
            Section {
                Toggle("Steps and sleep from Apple Health", isOn: Binding(
                    get: { healthOn },
                    set: { on in
                        if on {
                            Task { healthOn = await Health.requestAccess() }
                        } else {
                            healthOn = false
                        }
                    }
                ))
                .disabled(!Health.isAvailable)
                if healthOn {
                    Stepper(value: $stepGoal, in: 2000...30000, step: 500) {
                        HStack {
                            Text("Step goal")
                            Spacer()
                            Text(stepGoal.formatted()).foregroundStyle(Palette.muted)
                        }
                    }
                }
            } footer: {
                Text("Steps earn a Body point on your day score and show on Today with last night's sleep. To change access later: Settings app → Health → Data Access & Devices → Daily.")
            }
            Section {
                Toggle("Save workouts to Apple Health", isOn: Binding(
                    get: { saveWorkouts },
                    set: { on in
                        if on {
                            Task { saveWorkouts = await Health.requestWorkoutAccess() }
                        } else {
                            saveWorkouts = false
                        }
                    }
                ))
                .disabled(!Health.isAvailable)
            } footer: {
                Text("When you finish a workout, Daily adds it to Health with its time and estimated calories, so it counts toward your Activity rings. Nothing else is written.")
            }
        }
    }
}

struct TabBarSettingsPage: View {
    var body: some View {
        SettingsPage(title: "Tab bar", symbol: "square.grid.2x2.fill", tint: Palette.commute) {
            TabBarSettingsSection()
        }
    }
}
#endif

struct DataSettingsPage: View {
    @Environment(\.modelContext) private var context
    @AppStorage(DataStore.syncKey) private var iCloudSync = true
    @State private var exportURL: URL?
    @State private var backupMessage: String?
    @State private var importing = false
    @State private var pendingRestore: URL?
    @State private var confirmErase = false

    private var syncStatus: String {
        switch DataStore.mode {
        case .iCloud: return "Syncing"
        case .local(let reason): return reason
        }
    }

    var body: some View {
        SettingsPage(title: "iCloud & backup", symbol: "icloud.fill", tint: Palette.water) {
            Section {
                Toggle("Sync with iCloud", isOn: $iCloudSync)
                HStack {
                    Text("Right now")
                    Spacer()
                    Text(syncStatus).foregroundStyle(Palette.muted)
                }
            } footer: {
                Text("Keeps your meals, workouts, events, restaurants and journal the same on your iPhone and Mac, through your own iCloud. Turning it on or off takes effect the next time Daily opens.")
            }
            Section {
                Button("Create backup file") {
                    do {
                        exportURL = try Backup.export(context: context)
                        backupMessage = nil
                    } catch {
                        backupMessage = error.localizedDescription
                    }
                }
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Save or send the backup", systemImage: "square.and.arrow.up")
                    }
                }
                Button("Restore from a backup…") { importing = true }
                if let backupMessage {
                    Text(backupMessage).font(.daily(.footnote)).foregroundStyle(Palette.muted)
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("Save the file to iCloud Drive or Files every so often. Restoring replaces everything in the app with the backup.")
            }
            Section {
                Button("Delete all my data", role: .destructive) { confirmErase = true }
            } footer: {
                Text("Erases every meal, workout, event, recipe, restaurant, photo and journal entry on this device and in your iCloud, your settings and saved keys, and the Daily calendar. Your subscription isn't affected.")
            }
        }
        .confirmationDialog("Delete everything in Daily?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Delete all my data", role: .destructive) {
                do {
                    try Backup.eraseEverything(context: context)
                    backupMessage = "Everything was deleted. Daily will start fresh the next time it opens."
                } catch {
                    backupMessage = "Couldn't delete: " + error.localizedDescription
                }
            }
        } message: {
            Text("This can't be undone. Make a backup first if you might want it back.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { pendingRestore = url }
        }
        .confirmationDialog("Replace everything with this backup?",
                            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button("Replace all data", role: .destructive) {
                guard let url = pendingRestore else { return }
                do {
                    let count = try Backup.restore(from: url, context: context)
                    backupMessage = "Restored (\(count) meals, recipes, workouts and events)."
                } catch {
                    backupMessage = "Couldn't restore: " + error.localizedDescription
                }
                pendingRestore = nil
            }
        }
    }
}
