#if os(iOS)
import SwiftUI
import SwiftData

/// Plan the week: dinners, prep, groceries.
struct OnePlanPage: View {
    /// 0 is this week, 1 is next week.
    var weeksAhead = 1

    private enum Step: String, CaseIterable, Identifiable {
        case dinners, prep, groceries
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    private struct PickedDay: Identifiable {
        var day: Date
        var id: Date { day }
    }

    private static let lastWeek = 8

    @Environment(\.modelContext) private var context
    @State private var week: Int
    @State private var step: Step = .dinners
    @State private var picking: PickedDay?
    @State private var toast: OneToast?

    init(weeksAhead: Int = 1) {
        self.weeksAhead = weeksAhead
        _week = State(initialValue: min(max(weeksAhead, 0), Self.lastWeek))
    }

    var body: some View {
        OneScope { data in page(data) }
    }

    private func page(_ data: OneData) -> some View {
        let days = OnePlan.week(week, data: data)
        let dishes = OnePlan.dishes(in: days, data: data)
        return OnePage("Plan the week") {
            weekCard(days)
            tabs
            switch step {
            case .dinners: dinners(days, data)
            case .prep: prep(days, dishes, data)
            case .groceries: OneGroceryList(data: data, dishes: dishes, toast: $toast)
            }
        } action: {
            footer(days, dishes, data)
        }
        .oneToast($toast)
        .sheet(item: $picking) { picked in
            OnePickDinnerSheet(day: picked.day, data: data) { title in setDinner(title, on: picked.day, data) }
        }
    }

    // MARK: Which week, which step

    private func weekCard(_ days: [Date]) -> some View {
        HStack {
            weekButton("chevron.left", "The week before", by: -1)
            Spacer(minLength: 4)
            VStack(spacing: 1) {
                Text(OnePlan.weekTitle(week)).font(.daily(size: 20, weight: .bold)).tracking(-0.3)
                if let first = days.first, let last = days.last {
                    Text(OnePlan.range(from: first, to: last))
                        .font(.daily(size: 14, weight: .bold))
                        .foregroundStyle(Palette.muted)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            weekButton("chevron.right", "The week after", by: 1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func weekButton(_ symbol: String, _ label: String, by change: Int) -> some View {
        let target = week + change
        let can = (0...Self.lastWeek).contains(target)
        return Button { withAnimation(.snappy) { week = target } } label: {
            Image(systemName: symbol)
                .font(.daily(size: 17, weight: .bold))
                .foregroundStyle(can ? Palette.ink : Palette.idle)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!can)
        .accessibilityLabel(label)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases) { option in
                let on = option == step
                Button { go(option) } label: {
                    Text(option.title)
                        .font(.daily(size: 15, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Palette.bg : Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Palette.ink : Palette.card, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func go(_ option: Step) { withAnimation(.snappy) { step = option } }

    // MARK: The big button

    @ViewBuilder
    private func footer(_ days: [Date], _ dishes: [OnePlan.Dish], _ data: OneData) -> some View {
        switch step {
        case .dinners: dinnersFooter(days, dishes, data)
        case .prep:
            if !dishes.isEmpty {
                green("Make the grocery list") { makeList(dishes, data) }
            } else {
                green("Pick dinners first") { go(.dinners) }
            }
        case .groceries: EmptyView()
        }
    }

    @ViewBuilder
    private func dinnersFooter(_ days: [Date], _ dishes: [OnePlan.Dish], _ data: OneData) -> some View {
        let empty = OnePlan.emptyDinners(in: days, data: data)
        // Ranking the recipes is slow, so it waits for the tap.
        let hasChoices = data.recipes.contains { $0.feelingRaw != "disliked" && ($0.slot == .dinner || $0.slot == .lunch) }
        if !empty.isEmpty, hasChoices {
            Button { fill(empty, candidates(for: empty, days, data), days, data) } label: {
                Label(empty.count == 1 ? "Fill the empty dinner" : "Fill the \(empty.count) empty dinners",
                      systemImage: "sparkles")
            }
            .buttonStyle(greenStyle)
        } else if data.recipes.isEmpty {
            NavigationLink("Save a recipe first") { OneRecipesPage() }.buttonStyle(greenStyle)
        } else if !dishes.isEmpty {
            green(week == 0 ? "See the prep" : "Looks good, plan the prep") { go(.prep) }
        }
    }

    private var greenStyle: SpotButtonStyle { SpotButtonStyle(fill: Palette.food, ink: Palette.onAccent) }

    private func green(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(greenStyle)
    }

    // MARK: Dinners

    private func dinners(_ days: [Date], _ data: OneData) -> some View {
        OneCard {
            ForEach(days, id: \.self) { day in
                if day != days.first { OneDivider() }
                dinnerRow(day, data)
            }
        }
    }

    private func dinnerRow(_ day: Date, _ data: OneData) -> some View {
        let past = day < Calendar.current.startOfDay(for: data.now)
        let plan = data.plan(.dinner, on: day)?.title
        let title = plan ?? data.logged(.dinner, on: day).first?.name
        let trains = data.trains(on: day)
        let workout: String? = trains ? (data.workoutName(on: day) ?? "Training") : nil
        return Button { picking = PickedDay(day: day) } label: {
            HStack(spacing: 14) {
                dayColumn(day)
                VStack(alignment: .leading, spacing: 4) {
                    if let workout { workoutChip(workout) }
                    dinnerWords(title, past: past, reason: past ? nil : reason(plan, on: day, trains: trains, data))
                }
                Spacer(minLength: 4)
                if let title { dinnerPicture(title) }
            }
            .padding(.vertical, 10)
            .frame(minHeight: 78)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(past)
        .accessibilityHint(past ? "" : "Changes this dinner")
    }

    private func dayColumn(_ day: Date) -> some View {
        VStack(spacing: 0) {
            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.daily(size: 13, weight: .bold))
                .foregroundStyle(Palette.muted)
            Text(day.formatted(.dateTime.day())).font(.daily(size: 20, weight: .bold)).foregroundStyle(Palette.ink)
        }
        .frame(width: 42)
    }

    private func workoutChip(_ name: String) -> some View {
        Text(name)
            .font(.daily(size: 14, weight: .bold))
            .foregroundStyle(Palette.gymText)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Palette.gymTint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder
    private func dinnerWords(_ title: String?, past: Bool, reason: String?) -> some View {
        if let title {
            VStack(alignment: .leading, spacing: 1) {
                Text(title == MealPlan.eatOut ? "Eating out" : title)
                    .font(.daily(size: 17, weight: .bold))
                    .foregroundStyle(past ? Palette.muted : Palette.ink)
                if let reason {
                    Text(reason).font(.daily(size: 14)).foregroundStyle(Palette.foodText)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        } else if past {
            Text("Nothing planned").font(.daily(size: 15)).foregroundStyle(Palette.muted)
        } else {
            Text("Pick a dinner")
                .font(.daily(size: 16, weight: .bold))
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 15)
                .frame(maxWidth: 210, minHeight: 44, alignment: .leading)
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Palette.idle, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
        }
    }

    @ViewBuilder
    private func dinnerPicture(_ title: String) -> some View {
        if title == MealPlan.eatOut {
            Image(systemName: "mappin.and.ellipse")
                .font(.daily(size: 18, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 52)
                .accessibilityHidden(true)
        } else {
            OneDish(name: title, size: 52)
        }
    }

    private func reason(_ plan: String?, on day: Date, trains: Bool, _ data: OneData) -> String? {
        guard let plan, let recipe = data.recipe(for: plan) else { return nil }
        if plan.hasPrefix(Leftovers.prefix) { return nil }
        // Food whose last day is this one or the two after it.
        let last = Calendar.current.date(byAdding: .day, value: 2, to: day) ?? day
        let soon = OnePlan.saves(recipe.ingredients, stock: data.stock, through: last, now: data.now)
        let inTime = soon.map { $0.useBy >= day } ?? false
        return OnePlan.reason(protein: data.protein(of: plan), workout: trains ? data.workoutName(on: day) : nil,
                              saves: inTime ? soon?.name : nil)
    }

    // MARK: Changing dinners

    private func candidates(for empty: [Date], _ days: [Date], _ data: OneData) -> [OnePlan.Candidate] {
        guard let last = days.last else { return [] }
        let count = empty.count + taken(days, data).count
        return OnePlan.candidates(from: data.recipes, stock: data.stock, through: last, count: count, now: data.now)
    }

    private func taken(_ days: [Date], _ data: OneData) -> Set<String> {
        Set(days.compactMap { data.plan(.dinner, on: $0)?.title }.map { Leftovers.dish(from: $0) })
    }

    private func fill(_ empty: [Date], _ candidates: [OnePlan.Candidate], _ days: [Date], _ data: OneData) {
        let open = empty.map { OnePlan.EmptyDinner(day: $0, trains: data.trains(on: $0)) }
        let picks = OnePlan.fill(open, from: candidates, taken: taken(days, data))
        withAnimation(.snappy) {
            let undo = picks.map { OnePlan.setDinner($0.title, on: $0.day, plans: data.plans, context: context) }
            toast = OneToast("Filled " + OnePlan.counted(picks.count, "dinner", "dinners")) {
                for back in undo { back() }
            }
        }
    }

    private func setDinner(_ title: String?, on day: Date, _ data: OneData) {
        let weekday = day.formatted(.dateTime.weekday(.wide))
        let name = title == MealPlan.eatOut ? "Eating out" : title
        let text = name.map { weekday + ": " + PantryMatch.mid($0) } ?? weekday + " is empty again"
        withAnimation(.snappy) {
            toast = OneToast(text, undo: OnePlan.setDinner(title, on: day, plans: data.plans, context: context))
        }
    }

    // MARK: Prep

    @ViewBuilder
    private func prep(_ days: [Date], _ dishes: [OnePlan.Dish], _ data: OneData) -> some View {
        let cooks = OnePlan.cooks(for: dishes, recipes: data.recipes)
        let plan = OnePlan.prep(cooks, monday: days.first ?? data.now, now: data.now)
        if cooks.isEmpty {
            OneCard {
                Text("Nothing to cook yet. Pick some dinners, and this shows what to make ahead.")
                    .font(.daily(size: 17))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 14)
            }
        } else {
            if !plan.ahead.isEmpty {
                prepHero(plan, data.now)
                cookCard(plan.ahead, data)
            }
            if !plan.later.isEmpty {
                OneTitle(plan.ahead.isEmpty ? "Cook on the day" : "Later in the week")
                OneNote("Cooked food keeps about four days, so make these fresh.")
                cookCard(plan.later, data)
            }
        }
    }

    private func prepHero(_ plan: OnePlan.Prep, _ now: Date) -> some View {
        let dish = plan.ahead.first?.title ?? ""
        return OneHeroCard(fill: Palette.spotFood) {
            VStack(alignment: .leading, spacing: 6) {
                Text(prepTitle(plan.day, now))
                    .font(.daily(size: 32, weight: .bold))
                    .tracking(-0.8)
                    .accessibilityAddTraits(.isHeader)
                Text(OnePlan.cover(plan.ahead)).font(.daily(size: 16)).opacity(0.92)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.trailing, 108)
            .frame(minHeight: 110, alignment: .topLeading)
        }
        .overlay(alignment: .topTrailing) {
            OneDish(name: dish, size: 140).offset(x: 26, y: -18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func prepTitle(_ day: Date?, _ now: Date) -> String {
        guard let day else { return "Cook ahead" }
        let isToday = Calendar.current.isDate(day, inSameDayAs: now)
        let name = isToday ? "Today" : day.formatted(.dateTime.weekday(.wide))
        return name + ", " + MySchedule.prepStart.label + " to " + MySchedule.prepEnd.label
    }

    private func cookCard(_ cooks: [OnePlan.Cook], _ data: OneData) -> some View {
        OneCard {
            ForEach(cooks) { cook in
                if cook.id != cooks.first?.id { OneDivider() }
                if let recipe = data.recipe(for: cook.title) {
                    NavigationLink { OneRecipePage(recipe: recipe) } label: { cookRow(cook) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func cookRow(_ cook: OnePlan.Cook) -> some View {
        let spare = cook.meals - cook.dishes.count
        var detail = OnePlan.when(cook.dishes)
        if spare > 0 { detail += ", " + OnePlan.counted(spare, "meal", "meals") + " to spare" }
        let twice = cook.batches == 1 ? "" : "Make it \(cook.batches) times. "
        return OneRow(cook.title, detail: twice + detail) {
            HStack(spacing: 10) {
                Text(OnePlan.counted(cook.meals, "meal", "meals")).font(.daily(size: 15)).foregroundStyle(Palette.muted)
                OneChevron()
            }
        }
    }

    // MARK: Groceries

    private func makeList(_ dishes: [OnePlan.Dish], _ data: OneData) {
        let needs = OnePlan.needs(for: dishes, recipes: data.recipes)
        let missing = PantryMatch.shop(needs: needs, groceries: data.groceries, stock: data.stock, now: data.now).missing
        withAnimation(.snappy) {
            toast = missing.isEmpty ? OneToast("Nothing new to add") : OneGroceryList.put(missing, context: context)
            step = .groceries
        }
    }
}

/// Picks one dinner: leftovers at home, your recipes, eating out, or nothing.
private struct OnePickDinnerSheet: View {
    let day: Date
    let data: OneData
    let pick: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var current: String? { data.plan(.dinner, on: day)?.title }

    /// Leftovers and what you can make without shopping come first.
    private var options: [MealSwap.Option] {
        let words = search.trimmingCharacters(in: .whitespaces)
        // Snacks and breakfasts only show up when you search for them.
        let recipes = data.recipes.filter { words.isEmpty ? $0.slot == .dinner || $0.slot == .lunch : true }
        let stock = data.stock.filter { ($0.useBy ?? .distantFuture) >= Calendar.current.startOfDay(for: day) }
        let all = MealSwap.options(recipes: recipes.map { MealSwap.Source(name: $0.name, ingredients: $0.ingredients) },
                                   stock: stock.map { MealSwap.Stock(name: $0.name, status: Fridge.status(of: $0, now: data.now),
                                                                     isLeftover: $0.isLeftover) })
        return words.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(words) }
    }

    var body: some View {
        let list = options
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                OneSheetHeader("Dinner on " + day.formatted(.dateTime.weekday(.wide)), detail: detail)
                if data.recipes.count > 7 { searchField }
                if !list.isEmpty {
                    OneCard {
                        ForEach(list) { option in
                            if option.id != list.first?.id { OneDivider() }
                            row(option)
                        }
                    }
                } else if data.recipes.isEmpty {
                    OneNote("Save a recipe and it shows up here.")
                } else {
                    OneNote(search.isEmpty ? "None of your recipes are lunches or dinners."
                            : "No recipe with that name.")
                }
                OneCard {
                    otherRow("Eating out", symbol: "mappin.and.ellipse", title: MealPlan.eatOut)
                    if current != nil {
                        OneDivider()
                        otherRow("Leave it empty", symbol: "xmark", title: nil)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private var detail: String? {
        guard data.trains(on: day), let workout = data.workoutName(on: day) else { return nil }
        return "You train " + PantryMatch.mid(workout) + " that day."
    }

    private var searchField: some View {
        TextField("Search your recipes", text: $search)
            .font(.daily(size: 17))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .background(Palette.card, in: Capsule())
    }

    private func row(_ option: MealSwap.Option) -> some View {
        Button { choose(option.title) } label: {
            OneRow(option.title, detail: words(option), lead: { OneDish(name: option.title) }, trail: {
                if option.title == current { OneCheck(on: true) }
            })
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(option.title == current ? .isSelected : [])
    }

    private func words(_ option: MealSwap.Option) -> String {
        if option.isLeftover { return "In your kitchen now" }
        var parts: [String] = []
        if let soon = option.useSoon {
            parts.append("Uses up the " + PantryMatch.mid(soon))
        } else if option.haveAll {
            parts.append("You have it all")
        } else if !option.missing.isEmpty {
            parts.append("Buy " + OnePlan.counted(option.missing.count, "thing", "things"))
        }
        if let protein = data.protein(of: option.title) { parts.append("\(protein) g of protein") }
        return parts.joined(separator: ", ")
    }

    private func otherRow(_ name: String, symbol: String, title: String?) -> some View {
        Button { choose(title) } label: {
            OneRow(name, lead: { OneIcon(symbol) }, trail: {
                if let title, title == current { OneCheck(on: true) }
            })
        }
        .buttonStyle(.plain)
    }

    private func choose(_ title: String?) {
        pick(title)
        dismiss()
    }
}
#endif
