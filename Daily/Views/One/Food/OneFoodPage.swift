#if os(iOS)
import SwiftUI
import SwiftData

/// The Food tab: the next meal leads, then the day's meals around your workout, what to cook and the
/// week's shopping.
struct OneFoodPage: View {
    @Environment(\.modelContext) private var context
    @Environment(OneShell.self) private var shell: OneShell?
    @Query private var restaurants: [Restaurant]

    @State private var swapping: MealToSwap?
    @State private var logDraft: LogDraft?
    /// "Log something else" in the swap list: opens once that sheet has closed.
    @State private var draftAfterSwap: LogDraft?
    /// The meal whose entry is open, so deleting it opens the meal again.
    @State private var editing: MealSlot?
    @State private var leftovers: LeftoversDraft?
    @State private var toast: OneToast?

    /// A meal on a day, for the swap list.
    private struct MealToSwap: Identifiable {
        var slot: MealSlot
        var day: Date
        var id: String { DayKey.of(day) + slot.rawValue }
    }

    var body: some View {
        OneScope { data in page(data) }
    }

    private func page(_ data: OneData) -> some View {
        let items = data.items(on: data.now)
        let meals = OneFood.meals(on: data.now, data: data)
        let workout = items.first { $0.kind == .workout }

        return OnePage("") {
            OneDayStrip(data: data)
            if let next = OneFood.next(items, at: data.now), let slot = OneThing.mealSlot(of: next.id) {
                hero(next, slot: slot, workout: workout, data)
            } else {
                doneHero(meals, data)
            }
            dayCard(meals, workout: workout, data)
            cookNext(data)
            links(data)
        }
        .oneHeader("Food") { OneGear() }
        .oneToast($toast)
        .sheet(item: $swapping, onDismiss: {
            logDraft = draftAfterSwap
            draftAfterSwap = nil
        }) { meal in
            SwapMealSheet(slot: meal.slot, day: meal.day) {
                // Tomorrow's meal can be swapped, but there's nothing to log yet.
                if Calendar.current.isDateInToday(meal.day) {
                    draftAfterSwap = LogDraft(slot: meal.slot, source: .cooked)
                }
            }
        }
        .sheet(item: $logDraft, onDismiss: {
            if let slot = editing { OneFood.reopenIfCleared(slot, on: data.now, context: context) }
            editing = nil
        }) { draft in
            LogMealSheet(draft: draft)
        }
        .sheet(item: $leftovers) { draft in
            LeftoversSheet(draft: draft, day: data.now).presentationDetents([.medium, .large])
        }
    }

    // MARK: The next meal

    private func hero(_ item: OneThing.Item, slot: MealSlot, workout: OneThing.Item?, _ data: OneData) -> some View {
        let planned = data.isPlanned(slot, on: data.now)
        let out = data.plan(slot, on: data.now)?.isEatingOut == true
        let recipe = data.recipe(for: item.title)
        let when = OneFood.when(slot, start: item.start, workout: workout?.title, at: workout?.start)

        return OneHeroCard(fill: Palette.spotFood) {
            VStack(alignment: .leading, spacing: 0) {
                heroTitle(item.title)
                Text(planned ? when : OneFood.time(item.start) + ". Nothing planned yet.")
                    .font(.daily(size: 17))
                    .opacity(0.9)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            .frame(maxWidth: 190, minHeight: 112, alignment: .topLeading)
            if planned, !out { heroNumbers(protein: data.protein(of: item.title), calories: data.calories(of: item.title)) }
            Button(planned ? (out ? "Log it" : "Ate it") : "See what you can make") { eat(slot, data) }
                .buttonStyle(SpotButtonStyle())
                .padding(.top, 14)
            HStack(spacing: 4) {
                if planned {
                    OneQuietButton("Swap it") { swapping = MealToSwap(slot: slot, day: data.now) }
                }
                if let recipe {
                    NavigationLink { OneRecipePage(recipe: recipe) } label: {
                        quietLabel(slot == .dinner && !item.title.hasPrefix(Leftovers.prefix) ? "Cook it" : "See recipe")
                    }
                    .buttonStyle(.plain)
                } else {
                    NavigationLink { OneLogPage(slot: slot) } label: { quietLabel("Something else") }
                        .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .padding(.bottom, -10)
        }
        .overlay(alignment: .topTrailing) { heroPicture(item.title) }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// Hangs over the corner of the card.
    private func heroPicture(_ title: String) -> some View {
        DishPicture(name: Leftovers.dish(from: title))
            .frame(width: 168, height: 168)
            .offset(x: 34, y: -22)
            .allowsHitTesting(false)
    }

    private func heroTitle(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 34, weight: .bold))
            .tracking(-1)
            .lineLimit(4)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func heroNumbers(protein: Int?, calories: Int?) -> some View {
        if protein != nil || calories != nil {
            HStack(spacing: 0) {
                if let protein { Text("\(protein) g protein").font(.daily(size: 17, weight: .bold)) }
                if let calories {
                    Text((protein == nil ? "" : ", ") + calories.formatted() + " cal").font(.daily(size: 17)).opacity(0.9)
                }
            }
            .lineLimit(1)
            .padding(.top, 6)
        }
    }

    private func quietLabel(_ title: String) -> some View {
        Text(title)
            .font(.daily(size: 15, weight: .bold))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    /// Nothing left to eat today: how it went, and what tomorrow starts with.
    private func doneHero(_ meals: [OneFood.Meal], _ data: OneData) -> some View {
        let all = !meals.contains { !$0.done }
        return OneHeroCard(fill: Palette.spotFood) {
            heroTitle(all ? "That’s all your food today" : "That’s it for today")
            Text(OneFood.daySum(protein: data.proteinEaten(on: data.now), calories: data.caloriesEaten(on: data.now)))
                .font(.daily(size: 17))
                .opacity(0.9)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            tomorrow(data)
        }
    }

    @ViewBuilder
    private func tomorrow(_ data: OneData) -> some View {
        if let day = Calendar.current.date(byAdding: .day, value: 1, to: data.now),
           let first = data.items(on: day).first(where: { $0.kind == .meal }),
           let slot = OneThing.mealSlot(of: first.id) {
            let planned = data.isPlanned(slot, on: day)
            OneDivider().padding(.top, 14)
            OneRow(planned ? first.title : "Nothing picked yet",
                   detail: "Tomorrow, " + slot.title.lowercased() + " at " + OneFood.time(first.start)) {
                OneDish(name: first.title, size: 50)
            } trail: {
                Button(planned ? "Swap" : "Pick") { swapping = MealToSwap(slot: slot, day: day) }
                    .buttonStyle(SpotPillStyle(fill: Palette.heroOn.opacity(0.16), ink: Palette.heroOn))
            }
            .padding(.top, 4)
        }
    }

    // MARK: The day

    private func dayCard(_ meals: [OneFood.Meal], workout: OneThing.Item?, _ data: OneData) -> some View {
        OneCard {
            protein(meals, data)
            if let workout {
                let before = meals.filter { $0.start < workout.start }
                let after = meals.filter { $0.start >= workout.start }
                if !before.isEmpty { mealGroup("Before your workout", before, data) }
                training(workout, data)
                if !after.isEmpty { mealGroup("After", after, data) }
            } else {
                mealGroup("Today", meals, data)
            }
        }
    }

    private func protein(_ meals: [OneFood.Meal], _ data: OneData) -> some View {
        let segments = OneFood.segments(eaten: data.eaten(on: data.now).compactMap(\.protein),
                                        planned: meals.filter { !$0.done }.compactMap(\.protein),
                                        goal: MySchedule.proteinGoal)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(data.proteinEaten(on: data.now)) of \(MySchedule.proteinGoal) g protein")
                    .font(.daily(size: 17, weight: .bold))
                Spacer(minLength: 6)
                Text("\(data.caloriesEaten(on: data.now).formatted()) of \(MySchedule.calorieGoal.formatted()) cal")
                    .font(.daily(size: 15))
                    .foregroundStyle(Palette.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            OneFoodProteinBar(segments: segments)
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    private func mealGroup(_ title: String, _ meals: [OneFood.Meal], _ data: OneData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            OneLabel(title).padding(.top, 10).padding(.bottom, 6)
            ForEach(meals) { meal in
                OneDivider()
                mealRow(meal, data)
            }
        }
    }

    private func mealRow(_ meal: OneFood.Meal, _ data: OneData) -> some View {
        HStack(spacing: 0) {
            mealLink(meal, data)
            Button { check(meal, data) } label: {
                OneCheck(on: meal.done)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -9)
            .accessibilityLabel(meal.done ? meal.title + ", eaten" : "Ate " + meal.title)
        }
    }

    @ViewBuilder
    private func mealLink(_ meal: OneFood.Meal, _ data: OneData) -> some View {
        if let entry = meal.entry {
            Button { edit(entry) } label: { mealLabel(meal) }.buttonStyle(.plain)
        } else if let recipe = data.recipe(for: meal.title) {
            NavigationLink { OneRecipePage(recipe: recipe) } label: { mealLabel(meal) }.buttonStyle(.plain)
        } else {
            Button { swapping = MealToSwap(slot: meal.slot, day: data.now) } label: { mealLabel(meal) }.buttonStyle(.plain)
        }
    }

    private func mealLabel(_ meal: OneFood.Meal) -> some View {
        OneRow(meal.title, detail: OneFood.line(for: meal)) {
            OneDish(name: meal.title, size: 50)
        } trail: {
            EmptyView()
        }
    }

    private func training(_ workout: OneThing.Item, _ data: OneData) -> some View {
        Button { shell?.tab = .gym } label: {
            HStack(spacing: 13) {
                Image(systemName: workout.done ? "checkmark" : "dumbbell")
                    .font(.daily(size: 17, weight: .semibold))
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(workout.title + " at " + OneFood.time(workout.start))
                        .font(.daily(size: 17, weight: .bold))
                        .multilineTextAlignment(.leading)
                    Text(trainingLine(workout, data)).font(.daily(size: 14))
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                OneChevron()
            }
            .foregroundStyle(Palette.gymText)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 62)
            .background(Palette.gymTint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 6)
        .accessibilityHint("Opens Train")
    }

    private func trainingLine(_ workout: OneThing.Item, _ data: OneData) -> String {
        if workout.done { return "Done" }
        let minutes = Int(workout.end.timeIntervalSince(workout.start) / 60)
        let lifts = data.template(named: workout.title)?.exercises.count ?? 0
        let time = "about \(minutes) minutes"
        if lifts == 0 { return time.prefix(1).uppercased() + time.dropFirst() }
        return (lifts == 1 ? "1 lift, " : "\(lifts) lifts, ") + time
    }

    // MARK: Cook next

    @ViewBuilder
    private func cookNext(_ data: OneData) -> some View {
        if data.recipes.isEmpty {
            OneTitle("Cook next")
            OneCard {
                NavigationLink { OneAddRecipePage() } label: {
                    OneRow("Save your first recipe", detail: "Paste a link, scan a page or type it in", symbol: "plus")
                }
                .buttonStyle(.plain)
            }
        } else {
            OneTitle("Cook next") {
                NavigationLink { OneRecipesPage() } label: {
                    Text(data.recipes.count == 1 ? "Your recipe" : "All \(data.recipes.count) recipes")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            shelf(Array(OneFood.picks(data.recipes, stock: data.stock, now: data.now).prefix(8)))
        }
    }

    private func shelf(_ picks: [OneFood.Pick]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(picks) { pick in
                    NavigationLink { OneRecipePage(recipe: pick.recipe) } label: {
                        OneFoodTile(recipe: pick.recipe, haveAll: pick.haveAll, height: 122).frame(width: 142)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
        .padding(.horizontal, -18)
    }

    // MARK: The rest

    private func links(_ data: OneData) -> some View {
        let toBuy = data.groceries.filter { !$0.isDone }.count
        return OneCard {
            NavigationLink { OnePlanPage(weeksAhead: 1) } label: {
                linkRow("Plan next week", symbol: "calendar", value: OneFood.dinnersLine(dinnersToPick(data)))
            }
            OneDivider()
            NavigationLink { OneLogPage() } label: {
                linkRow("Log something else", symbol: "pencil", value: "Or eating out")
            }
            OneDivider()
            NavigationLink { OneGroceriesPage() } label: {
                linkRow("Groceries", symbol: "cart", value: toBuy == 0 ? "Nothing to buy" : "\(toBuy) to buy")
            }
            OneDivider()
            NavigationLink { OneEatingOutPage() } label: {
                linkRow("Restaurants", symbol: "mappin.and.ellipse",
                        value: restaurants.isEmpty ? "None saved yet" : "\(restaurants.count) saved")
            }
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private func linkRow(_ title: String, symbol: String, value: String) -> some View {
        OneRow(title) {
            Image(systemName: symbol).font(.daily(size: 18, weight: .semibold)).frame(width: 26)
        } trail: {
            Text(value)
                .font(.daily(size: 15))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.trailing)
        }
    }

    private func dinnersToPick(_ data: OneData) -> Int {
        let ahead = Calendar.current.date(byAdding: .day, value: 7, to: data.now) ?? data.now
        return data.week(of: ahead).filter { data.plan(.dinner, on: $0) == nil }.count
    }

    // MARK: Doing things

    private func eat(_ slot: MealSlot, _ data: OneData) {
        switch MealLog.eat(slot, on: data.now, data: data, context: context) {
        case .logged(let text, let undo): toast = OneToast(text, undo: undo)
        case .leftovers(let draft): leftovers = draft
        case .eatingOut(let draft): logDraft = draft
        case .nothingPlanned: swapping = MealToSwap(slot: slot, day: data.now)
        }
    }

    private func edit(_ entry: FoodEntry) {
        editing = entry.slot
        logDraft = LogDraft(slot: entry.slot, source: entry.source, name: entry.name, entry: entry)
    }

    /// The circle at the end of a row. A logged meal opens so you can change or delete it; one that was
    /// only checked off opens again.
    private func check(_ meal: OneFood.Meal, _ data: OneData) {
        if let entry = meal.entry {
            edit(entry)
        } else if meal.done {
            let day = data.now
            OneFood.clearCheck(meal.slot, on: day, context: context)
            toast = OneToast(meal.slot.title + " is open again") {
                context.insert(BlockCheck(dayKey: DayKey.of(day), blockID: meal.slot.rawValue))
            }
        } else {
            eat(meal.slot, data)
        }
    }
}

/// Protein as one bar: a piece per meal, filled once you've eaten it.
struct OneFoodProteinBar: View {
    let segments: [OneFood.Segment]

    var body: some View {
        GeometryReader { geo in
            let gaps = CGFloat(max(segments.count - 1, 0)) * 3
            let width = max(geo.size.width - gaps, 0)
            HStack(spacing: 3) {
                ForEach(segments) { segment in
                    Rectangle()
                        .fill(color(segment.part))
                        .frame(width: width * CGFloat(segment.share))
                }
            }
        }
        .frame(height: 14)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private func color(_ part: OneFood.Part) -> Color {
        switch part {
        case .eaten: return Palette.food
        case .planned: return Palette.foodTint
        case .open: return Palette.circle
        }
    }
}

/// A recipe as a picture with its name, on Food and in the recipe list.
struct OneFoodTile: View {
    let recipe: Recipe
    let haveAll: Bool
    var height: CGFloat = 128

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            DishPicture(name: recipe.name)
                .padding(7)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .padding(.bottom, 6)
            Text(recipe.name)
                .font(.daily(size: 16, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
            Text(OneFood.line(for: recipe))
                .font(.daily(size: 14))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
            if haveAll {
                Text("You have it all").font(.daily(size: 14, weight: .bold)).foregroundStyle(Palette.foodText)
            }
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
#endif
