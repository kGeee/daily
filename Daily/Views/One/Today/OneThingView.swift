#if os(iOS)
import SwiftUI
import SwiftData

/// Today as one thing at a time: the next meal, workout, ride or meeting fills the page.
/// Tapping the thin line opens the whole day.
struct OneThingView: View {
    @Binding var zoom: OneZoom

    @Environment(\.modelContext) private var context
    @Environment(OneShell.self) private var shell: OneShell?
    @Query private var water: [WaterEntry]
    @AppStorage(OneThing.commuteKey) private var showCommute = true
    @AppStorage(OneThing.waterKey) private var showWater = false
    @AppStorage(OneThing.caloriesKey) private var showCalories = false
    @AppStorage(OneThing.nowKey) private var showNow = true
    @AppStorage(OneThing.stepsKey) private var showSteps = false
    @AppStorage(OneThing.sleepKey) private var showSleep = false
    @AppStorage(OneThing.photoKey) private var showPhoto = false

    @State private var swapping: MealSlot?
    @State private var logDraft: LogDraft?
    /// "Log something else" in the swap list: opens once that sheet has closed.
    @State private var draftAfterSwap: LogDraft?
    @State private var leftovers: LeftoversDraft?
    @State private var stepEdit: StepDayEdit?
    @State private var toast: OneToast?
    @State private var steps: Int?
    @State private var sleep: TimeInterval?

    var body: some View {
        OneScope { data in page(data) }
            .task(id: "\(showSteps)|\(showSleep)") { await loadHealth() }
    }

    private func page(_ data: OneData) -> some View {
        let now = data.now
        let items = data.items(on: now)
        let spot = OneThing.spot(at: now, items: items)
        let isEmpty = isBlank(items, data)
        let fill = isEmpty ? Palette.spotQuiet : color(for: spot.big)

        return GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if isEmpty {
                        emptyDay(height: geo.size.height, fill: fill)
                    } else {
                        if showNow { thinLine(spot.line, data) }
                        Spacer(minLength: 12)
                        picture(spot, items: items, fill: fill, data)
                            .frame(maxWidth: .infinity)
                            .frame(height: min(max(geo.size.height * 0.36, 170), 280))
                        Spacer(minLength: 12)
                        words(spot, data)
                        actions(spot, data)
                    }
                    if showCommute, !isRiding(spot.big) { ticket(items: items, data) }
                    extras(data)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(Palette.heroOn)
        .environment(\.oneOnFill, true)
        .background(fill.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(fill, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .oneHeader(now.formatted(.dateTime.weekday(.wide)), onFill: true) {
            OneZoomControl(zoom: $zoom, onFill: true)
        }
        .oneBar(.fill(fill))
        .animation(.snappy, value: spot)
        .oneToast($toast)
        .sheet(item: $swapping, onDismiss: {
            logDraft = draftAfterSwap
            draftAfterSwap = nil
        }) { slot in
            SwapMealSheet(slot: slot, day: now) { draftAfterSwap = LogDraft(slot: slot, source: .cooked) }
        }
        .sheet(item: $logDraft) { draft in LogMealSheet(draft: draft) }
        .sheet(item: $leftovers) { draft in
            LeftoversSheet(draft: draft, day: now).presentationDetents([.medium, .large])
        }
        .sheet(item: $stepEdit) { edit in StepDayEditor(edit: edit) }
    }

    /// Nothing eaten, no meal planned and nothing else in the day.
    private func isBlank(_ items: [OneThing.Item], _ data: OneData) -> Bool {
        guard data.eaten(on: data.now).isEmpty else { return false }
        for item in items where item.kind != .quiet {
            guard let slot = OneThing.mealSlot(of: item.id) else { return false }
            if data.plan(slot, on: data.now) != nil { return false }
        }
        return true
    }

    /// Before anything is planned: the slices, all faint, and one way to start.
    @ViewBuilder
    private func emptyDay(height: CGFloat, fill: Color) -> some View {
        Spacer(minLength: 12)
        DaySlices(now: 0, symbol: "sun.max.fill", fill: fill)
            .frame(maxWidth: .infinity)
            .frame(height: min(max(height * 0.36, 170), 280))
        Spacer(minLength: 12)
        headline("Nothing planned")
        why("Say what you’ll eat or do, and Daily puts it in order.")
        Button("Add the first thing") { shell?.showAdd = true }.buttonStyle(SpotButtonStyle())
        HStack(spacing: 4) {
            NavigationLink { OnePlanPage(weeksAhead: 0) } label: { quietLabel("Plan the week") }
            NavigationLink { OneRecipesPage() } label: { quietLabel("Pick a recipe") }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func quietLabel(_ title: String) -> some View {
        Text(title)
            .font(.daily(size: 15, weight: .bold))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    private func loadHealth() async {
        guard Health.isEnabled else { return }
        if showSteps { steps = await Health.steps(on: Date()) }
        if showSleep { sleep = await Health.sleep(endingOn: Date()) }
    }

    // MARK: What's on the page

    private func color(for big: OneThing.Big) -> Color {
        switch big {
        case .task(let item): return item.kind == .meal ? Palette.spotFood : Palette.spotGym
        case .on(let item):
            switch item.kind {
            case .event: return Palette.spotEvent
            case .ride: return Palette.spotRide
            default: return Palette.spotQuiet
            }
        case .free, .dayDone: return Palette.spotQuiet
        }
    }

    private func isRiding(_ big: OneThing.Big) -> Bool {
        if case .on(let item) = big { return item.kind == .ride }
        return false
    }

    // MARK: Thin line

    private func thinLine(_ line: OneThing.Line?, _ data: OneData) -> some View {
        HStack(spacing: 8) {
            NavigationLink {
                OneDayListPage()
            } label: {
                HStack(spacing: 11) {
                    lineText(line, data.now)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens your whole day")
            if case .waiting(let item) = line {
                Button(item.kind == .meal ? "Ate it" : "Start") { act(on: item, data) }
                    .buttonStyle(SpotPillStyle())
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .background(Palette.scrim.opacity(0.17), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.top, 8)
    }

    @ViewBuilder
    private func lineText(_ line: OneThing.Line?, _ now: Date) -> some View {
        switch line {
        case .now(let item):
            lineLabel("Now", item.title, symbol: item.symbol)
            Spacer(minLength: 4)
            lineCountdown(to: item.end, now)
        case .free(let until):
            lineLabel("Now", "free", symbol: "sun.max")
            Spacer(minLength: 4)
            if let until { lineCountdown(to: until, now) }
        case .next(let item):
            lineLabel("Next", item.title, symbol: item.symbol)
            Spacer(minLength: 4)
            Text(time(item.start)).font(.daily(size: 15, weight: .bold))
        case .waiting(let item):
            lineLabel("Waiting", item.title, symbol: item.symbol)
        case nil:
            lineLabel("Today", "see the whole day", symbol: "list.bullet")
        }
    }

    private func lineLabel(_ label: String, _ title: String, symbol: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.daily(size: 16, weight: .semibold))
            (Text(label + ": ").font(.daily(size: 15, weight: .bold)) + Text(title).font(.daily(size: 15)))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func lineCountdown(to end: Date, _ now: Date) -> some View {
        if end > now {
            HStack(spacing: 4) {
                Text(timerInterval: now...end, countsDown: true).monospacedDigit()
                Text("left")
            }
            .font(.daily(size: 15, weight: .bold))
            .fixedSize()
        }
    }

    // MARK: Big spot

    @ViewBuilder
    private func picture(_ spot: OneThing.Spot, items: [OneThing.Item], fill: Color, _ data: OneData) -> some View {
        switch spot.big {
        case .task(let item) where item.kind == .meal:
            DishPicture(name: Leftovers.dish(from: item.title))
        case .task:
            OneLiftPicture(exercise: template(data)?.exercises.first, workout: data.workoutName(on: data.now) ?? "")
        case .on(let item):
            DaySlices(now: sliceIndex(items, data.now), symbol: item.symbol, fill: fill)
        case .free:
            DaySlices(now: sliceIndex(items, data.now), symbol: "sun.max.fill", fill: fill)
        case .dayDone:
            DaySlices(now: 6, symbol: "checkmark", fill: fill)
        }
    }

    private func sliceIndex(_ items: [OneThing.Item], _ now: Date) -> Int {
        let workout = items.first { $0.kind == .workout }.map { (start: $0.start, end: $0.end) }
        let work = items.first { $0.kind == .work }?.start ?? MySchedule.workStart.on(now)
        return min(OneThing.slice(at: now, workStart: work, lunch: MySchedule.lunch.on(now),
                                  dinner: MySchedule.dinner.on(now), workout: workout, finished: false), 5)
    }

    @ViewBuilder
    private func words(_ spot: OneThing.Spot, _ data: OneData) -> some View {
        switch spot.big {
        case .task(let item):
            headline(item.title)
            why(item.kind == .meal ? mealWhy(item, data) : workoutWhy(item, data))
        case .on(let item):
            let after: String = spot.waiting.map { ", then " + $0.title } ?? ""
            headline(item.kind == .work ? "Working" : item.title)
            why("Until " + time(item.end) + after)
            countdown(to: item.end, data.now)
        case .free(let until):
            headline("Free")
            if let until {
                why("Until " + time(until))
                countdown(to: until, data.now)
            }
        case .dayDone:
            headline("That’s the day")
            why(dayDoneWhy(data))
        }
    }

    private func headline(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 46, weight: .bold))
            .tracking(-1.6)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func why(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 17))
            .opacity(0.92)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
            .padding(.bottom, 14)
    }

    @ViewBuilder
    private func countdown(to end: Date, _ now: Date) -> some View {
        if end > now {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(timerInterval: now...end, countsDown: true)
                    .font(.daily(size: 46, weight: .bold).monospacedDigit())
                    .tracking(-1.6)
                    .fixedSize()
                Text("left").font(.daily(size: 19))
            }
            .padding(.top, -10)
            .padding(.bottom, 14)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ spot: OneThing.Spot, _ data: OneData) -> some View {
        if case .task(let item) = spot.big {
            Button(mainLabel(item, data)) { act(on: item, data) }
                .buttonStyle(SpotButtonStyle())
            HStack(spacing: 4) {
                if let slot = OneThing.mealSlot(of: item.id) {
                    if data.isPlanned(slot, on: data.now) { OneQuietButton("Swap") { swapping = slot } }
                    OneQuietButton("Something else") { logDraft = LogDraft(slot: slot, source: .cooked) }
                    OneQuietButton("Skip") { skip(item, data) }
                } else if let block = data.blocks(on: data.now).first(where: { $0.id == item.id }) {
                    OneQuietButton("Change time") { stepEdit = StepDayEdit(block: block, day: data.now) }
                    OneQuietButton("Rest today") {
                        toast = OneToast("Rest today", undo: MealLog.rest(step: block.id, on: data.now))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
            .padding(.bottom, 8)
        }
    }

    private func mainLabel(_ item: OneThing.Item, _ data: OneData) -> String {
        guard let slot = OneThing.mealSlot(of: item.id) else {
            if data.openSession != nil { return "Back to your workout" }
            return data.workoutName(on: data.now).map { "Start " + $0.lowercased() } ?? "Start training"
        }
        guard data.isPlanned(slot, on: data.now) else { return "See what you can make" }
        return data.plan(slot, on: data.now)?.isEatingOut == true ? "Log it" : "Ate it"
    }

    private func act(on item: OneThing.Item, _ data: OneData) {
        guard let slot = OneThing.mealSlot(of: item.id) else {
            startWorkout(data)
            return
        }
        switch MealLog.eat(slot, on: data.now, data: data, context: context) {
        case .logged(let text, let undo): toast = OneToast(text, undo: undo)
        case .leftovers(let draft): leftovers = draft
        case .eatingOut(let draft): logDraft = draft
        case .nothingPlanned: swapping = slot
        }
    }

    private func skip(_ item: OneThing.Item, _ data: OneData) {
        guard let undo = MealLog.skip(item.id, on: data.now, data: data, context: context) else { return }
        toast = OneToast(item.title + " skipped", undo: undo)
    }

    private func startWorkout(_ data: OneData) {
        if data.openSession == nil, let template = template(data) {
            WorkoutStarter.start(template, allSets: data.sets, context: context)
        }
        shell?.tab = .gym
    }

    private func template(_ data: OneData) -> WorkoutTemplate? {
        data.template(named: data.workoutName(on: data.now))
    }

    // MARK: The sentence under the name

    private func mealWhy(_ item: OneThing.Item, _ data: OneData) -> String {
        guard let slot = OneThing.mealSlot(of: item.id), data.isPlanned(slot, on: data.now) else {
            return time(item.start) + ". Nothing planned yet."
        }
        if data.plan(slot, on: data.now)?.isEatingOut == true { return time(item.start) + ". Log it when you’ve ordered." }
        let eaten = data.proteinEaten(on: data.now)
        var text = time(item.start)
        if slot == .snack, data.session(on: data.now)?.finishedAt != nil { text = "After your workout" }
        if let protein = data.protein(of: item.title) {
            text += ", \(protein) g of protein."
            if slot == .dinner { return text + " That gets you to \(eaten + protein) for the day." }
        } else {
            text += "."
        }
        if item.title.hasPrefix(Leftovers.prefix), let useBy = data.leftover(of: item.title)?.useBy {
            text += " Good until " + useBy.formatted(.dateTime.weekday(.wide)) + "."
        }
        return text
    }

    private func workoutWhy(_ item: OneThing.Item, _ data: OneData) -> String {
        let minutes = Int(item.end.timeIntervalSince(item.start) / 60)
        var text = time(item.start) + ", about \(minutes) minutes."
        if let first = template(data)?.exercises.first {
            text += " Start with " + first.lowercased()
            if let target = data.target(for: first), target.weight > 0 {
                text += " at \(Coach.format(target.weight)) × \(target.reps)"
            }
            text += "."
        }
        let eaten = data.proteinEaten(on: data.now)
        if eaten > 0 { text += " You’ve had \(eaten) g of protein." }
        return text
    }

    private func dayDoneWhy(_ data: OneData) -> String {
        let trained = data.session(on: data.now)?.finishedAt != nil
        let eaten = data.proteinEaten(on: data.now)
        if eaten > 0 { return "\(eaten) g of protein" + (trained ? " and a workout." : ".") }
        return trained ? "You trained today." : "Nothing left to do."
    }

    // MARK: Commute

    /// Your next ride: today's, or tomorrow's first once today's are done.
    @ViewBuilder
    private func ticket(items: [OneThing.Item], _ data: OneData) -> some View {
        if let ride = OneThing.nextRide(at: data.now, items: items) {
            ticketLink(ride, tomorrow: false, now: data.now)
        } else if let ride = tomorrowsRide(data) {
            ticketLink(ride, tomorrow: true, now: data.now)
        }
    }

    private func tomorrowsRide(_ data: OneData) -> OneThing.Item? {
        let cal = Calendar.current
        guard let day = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: data.now)) else { return nil }
        return data.planner.blocks(for: day, lunchNote: nil, dinnerNote: nil)
            .first { $0.isDeparture }
            .map { OneThing.item(from: $0, done: false) }
    }

    private func ticketLink(_ ride: OneThing.Item, tomorrow: Bool, now: Date) -> some View {
        let leaveBy = ride.leaveBy ?? ride.start
        let minutes = Int((leaveBy.timeIntervalSince(now) / 60).rounded(.up))
        let soon = !tomorrow && (0...15).contains(minutes)
        return NavigationLink {
            OneCommutePage()
        } label: {
            HStack(spacing: 13) {
                Image(systemName: ride.symbol).font(.daily(size: 22, weight: .semibold)).frame(width: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ride.title).font(.daily(size: 17, weight: .bold)).lineLimit(1)
                    Text(tomorrow ? "Tomorrow at " + time(ride.start) : time(ride.start) + ", there by " + time(ride.end))
                        .font(.daily(size: 14)).opacity(0.9).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(spacing: 0) {
                    Text(soon ? "Leave in" : "Leave by").font(.daily(size: 13)).opacity(0.9)
                    Text(soon ? "\(minutes) min" : time(leaveBy))
                        .font(.daily(size: 20, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: 88)
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(minHeight: 68)
            .background(Palette.spotRide, in: TicketShape())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .accessibilityHint("Opens your commute")
    }

    // MARK: Extras (Settings → What shows on Today)

    @ViewBuilder
    private func extras(_ data: OneData) -> some View {
        if showWater { waterRow(data.now) }
        if showCalories {
            extraRow("Calories", symbol: "flame.fill",
                     value: "\(data.caloriesEaten(on: data.now).formatted()) of \(MySchedule.calorieGoal.formatted())")
        }
        if showSteps, let steps {
            extraRow("Steps", symbol: "figure.walk", value: "\(steps.formatted()) of \(Health.stepGoal.formatted())")
        }
        if showSleep, let sleep {
            extraRow("Slept", symbol: "moon.fill", value: Health.sleepLabel(sleep))
        }
        if showPhoto {
            NavigationLink { OnePhotoPage() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "camera.fill").font(.daily(size: 15, weight: .semibold)).frame(width: 22)
                    Text("Today’s photo").font(.daily(size: 15))
                    Spacer()
                    OneChevron()
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func extraRow(_ title: String, symbol: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.daily(size: 15, weight: .semibold)).frame(width: 22)
            Text(title).font(.daily(size: 15))
            Spacer()
            Text(value).font(.daily(size: 15, weight: .bold))
        }
        .frame(minHeight: 48)
    }

    private func waterRow(_ now: Date) -> some View {
        let ounces = water.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.reduce(0) { $0 + $1.ounces }
        return HStack(spacing: 10) {
            Image(systemName: "drop.fill").font(.daily(size: 15, weight: .semibold)).frame(width: 22)
            Text("Water").font(.daily(size: 15))
            Spacer()
            Text("\(ounces) of \(MySchedule.waterGoalOz) oz").font(.daily(size: 15, weight: .bold))
            Button("+8") { context.insert(WaterEntry(ounces: 8)) }
                .buttonStyle(SpotPillStyle(fill: Palette.heroOn.opacity(0.16), ink: Palette.heroOn))
                .accessibilityLabel("Add 8 ounces of water")
        }
        .frame(minHeight: 48)
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

private extension OneThing.Spot {
    /// The meal or workout that's holding for a meeting or ride to end.
    var waiting: OneThing.Item? {
        if case .waiting(let item)? = line { return item }
        return nil
    }
}
#endif
