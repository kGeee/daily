import SwiftUI
import SwiftData

struct FoodView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case today = "Today"
        case plan = "Groceries"
        case recipes = "Recipes"
        case places = "Restaurants"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .today
    @State private var showReview = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom) {
                    ScreenHeader(eyebrow: Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                                 title: "Food")
                    Spacer()
                    Button {
                        showReview = true
                    } label: {
                        Label("Review", systemImage: "chart.bar.xaxis")
                            .font(.daily(.footnote).weight(.bold))
                            .foregroundStyle(Palette.foodText)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(Palette.foodTint, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                PillSegment(Tab.allCases, selection: $tab) { $0.rawValue }

                ZStack(alignment: .top) {
                    switch tab {
                    case .today:
                        FoodTodaySection()
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    case .plan:
                        GroceriesSection()
                            .transition(.opacity)
                    case .recipes:
                        RecipesSection()
                            .transition(.opacity)
                    case .places:
                        RestaurantsSection()
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .animation(.snappy(duration: 0.3), value: tab)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 100)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
        .sheet(isPresented: $showReview) {
            WeekReviewView()
        }
    }
}

extension MealSlot {
    var symbol: String {
        switch self {
        case .breakfast: return "sunrise.fill"
        case .lunch: return "sun.max.fill"
        case .dinner: return "moon.stars.fill"
        case .snack: return "carrot.fill"
        }
    }
}

// MARK: - Today

struct LogDraft: Identifiable {
    let id = UUID()
    var slot: MealSlot
    var source: MealSource
    var name: String = ""
    /// Set when editing something already logged.
    var entry: FoodEntry? = nil
    /// A saved restaurant this meal was at.
    var restaurantID: UUID? = nil
}

struct FoodTodaySection: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FoodEntry.date) private var entries: [FoodEntry]
    @Query(sort: \Recipe.createdAt) private var recipes: [Recipe]
    @Query private var plans: [MealPlan]
    @State private var draft: LogDraft?
    @Query(sort: \WorkoutSession.date, order: .reverse) private var workouts: [WorkoutSession]

    private var burnedToday: Int {
        workouts.filter { $0.finishedAt != nil && Calendar.current.isDateInToday($0.date) }
            .reduce(0) { $0 + Burn.calories(for: $1) }
    }

    private func plan(for slot: MealSlot) -> MealPlan? {
        let key = DayKey.of(Date())
        return plans.first { $0.dayKey == key && $0.slot == slot }
    }

    private var todays: [FoodEntry] {
        entries.filter { Calendar.current.isDateInToday($0.date) }
    }

    private var thisWeek: [FoodEntry] {
        guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: Date()) else { return [] }
        return entries.filter { week.contains($0.date) }
    }

    var body: some View {
        VStack(spacing: 14) {
            summaryCard
            weekCard
            mealsCard
            prepCard
        }
        .animation(.snappy(duration: 0.3), value: todays.count)
        .sensoryFeedback(.success, trigger: todays.count)
        .sheet(item: $draft) { d in
            LogMealSheet(draft: d)
        }
    }

    // MARK: Summary

    private var summaryCard: some View {
        let calories = todays.compactMap { $0.calories }.reduce(0, +)
        let protein = todays.compactMap { $0.protein }.reduce(0, +)
        let carbs = todays.compactMap { $0.carbs }.reduce(0, +)
        let fat = todays.compactMap { $0.fat }.reduce(0, +)
        let goal = max(MySchedule.calorieGoal, 1)
        let progress = Double(calories) / Double(goal)
        let left = goal - calories

        return HStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Palette.idle, lineWidth: 12)
                Circle()
                    .trim(from: 0, to: min(progress, 1))
                    .stroke(progress > 1.1 ? Palette.gym : Palette.food,
                            style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.snappy(duration: 0.5), value: progress)
                VStack(spacing: 0) {
                    Text(calories.formatted())
                        .font(.daily(size: 26, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.numericText())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("of \(goal.formatted()) cal")
                        .font(.daily(.caption2).weight(.semibold))
                        .foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 14)
            }
            .frame(width: 118, height: 118)

            VStack(alignment: .leading, spacing: 12) {
                macroRow("Protein", grams: protein, goal: MySchedule.proteinGoal, color: Palette.food)
                macroRow("Carbs", grams: carbs, goal: nil, color: Palette.water)
                macroRow("Fat", grams: fat, goal: nil, color: Palette.gym)
                Text(left >= 0 ? "\(left.formatted()) cal left" : "\((-left).formatted()) cal over")
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(left >= 0 ? Palette.foodText : Palette.gymText)
                if burnedToday > 0 {
                    Label("\(burnedToday) burned at the gym", systemImage: "flame.fill")
                        .font(.daily(.caption).weight(.semibold))
                        .foregroundStyle(Palette.gymText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card(padding: 18)
    }

    private func macroRow(_ name: String, grams: Int, goal: Int?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(name)
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.muted)
                Spacer()
                (Text("\(grams)g").font(.daily(.subheadline).weight(.heavy)).foregroundStyle(Palette.ink)
                 + Text(goal.map { " / \($0)g" } ?? "").font(.daily(.caption)).foregroundStyle(Palette.muted))
                    .contentTransition(.numericText())
            }
            if let goal {
                GoalBar(progress: Double(grams) / Double(max(goal, 1)), color: color)
            }
        }
    }

    private var weekCard: some View {
        let home = thisWeek.filter { $0.source.isHome }.count
        let out = thisWeek.count - home
        let total = max(home + out, 1)
        let over = out > MySchedule.eatOutGoalPerWeek

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                SectionLabel(text: "This week")
                (Text("\(home)").font(.daily(.headline).weight(.heavy)).foregroundStyle(Palette.food)
                 + Text(" home").font(.daily(.caption).weight(.semibold)).foregroundStyle(Palette.muted))
                (Text("\(out)").font(.daily(.headline).weight(.heavy)).foregroundStyle(Palette.work)
                 + Text(" out").font(.daily(.caption).weight(.semibold)).foregroundStyle(Palette.muted))
                Spacer()
                Text("goal ≤ \(MySchedule.eatOutGoalPerWeek) out")
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(over ? Palette.gymText : Palette.muted)
            }
            GeometryReader { geo in
                HStack(spacing: 3) {
                    if home + out == 0 {
                        Capsule().fill(Palette.idle)
                    } else {
                        Rectangle().fill(Palette.food)
                            .frame(width: max(0, (geo.size.width - 3) * CGFloat(home) / CGFloat(total)))
                        // Eating out isn't a failure: neutral, not red.
                        Rectangle().fill(Palette.work.opacity(0.55))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
        }
        .card(padding: 16)
    }

    // MARK: Meals

    private var mealsCard: some View {
        VStack(spacing: 0) {
            ForEach(MealSlot.allCases) { slot in
                slotSection(slot)
                if slot != MealSlot.allCases.last {
                    Rectangle().fill(Palette.line).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func slotSection(_ slot: MealSlot) -> some View {
        let items = todays.filter { $0.slot == slot }
        let subtotal = items.compactMap { $0.calories }.reduce(0, +)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: slot.symbol)
                    .font(.daily(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.food)
                    .frame(width: 32, height: 32)
                    .background(Palette.foodTint, in: Circle())
                Text(slot.title)
                    .font(.daily(.headline))
                    .foregroundStyle(Palette.ink)
                if subtotal > 0 {
                    Text("\(subtotal) cal")
                        .font(.daily(.caption).weight(.semibold))
                        .foregroundStyle(Palette.muted)
                }
                Spacer()
                Menu {
                    ForEach(MealSource.allCases) { source in
                        Button(source.title, systemImage: source.isHome ? "house.fill" : "takeoutbag.and.cup.and.straw.fill") {
                            startLog(slot: slot, source: source)
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.daily(size: 14, weight: .heavy))
                        .foregroundStyle(Palette.onAccent)
                        .frame(width: 32, height: 32)
                        .background(Palette.food, in: Circle())
                }
                .accessibilityLabel("Log \(slot.title)")
            }

            if items.isEmpty {
                if let planned = plan(for: slot) {
                    plannedRow(planned, slot: slot)
                } else {
                    Text("Nothing logged yet")
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.faint)
                        .padding(.leading, 42)
                }
            }
            ForEach(items) { entry in
                entryRow(entry)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .padding(.vertical, 14)
    }

    private func plannedRow(_ planned: MealPlan, slot: MealSlot) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Planned")
                    .font(.daily(.caption2).weight(.bold))
                    .foregroundStyle(Palette.muted)
                Text(planned.isEatingOut ? "Eating out" : planned.title)
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(planned.isEatingOut ? "Log it" : "Ate it") {
                if planned.isEatingOut {
                    draft = LogDraft(slot: slot, source: .out)
                } else {
                    let recipe = recipes.first { $0.name == planned.title }
                    let amount = recipe?.unitsPerMeal ?? 1
                    let n = recipe?.nutrition(for: amount)
                    var title = planned.title
                    if let recipe, recipe.hasCustomUnit {
                        title += " (" + recipe.amountLabel(amount) + ")"
                    }
                    context.insert(FoodEntry(slot: slot, name: title, source: .prepped,
                                             calories: n?.calories, protein: n?.protein,
                                             carbs: n?.carbs, fat: n?.fat))
                }
            }
            .font(.daily(.caption).weight(.heavy))
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(planned.isEatingOut ? Palette.work : Palette.food, in: Capsule())
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(Palette.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.leading, 42)
    }

    private func entryRow(_ entry: FoodEntry) -> some View {
        Button {
            draft = LogDraft(slot: entry.slot, source: entry.source, name: entry.name, entry: entry)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.name)
                        .font(.daily(.subheadline).weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        sourceTag(entry.source)
                        if let line = macroLine(entry) {
                            Text(line)
                                .font(.daily(.caption))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.leading, 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") {
                draft = LogDraft(slot: entry.slot, source: entry.source, name: entry.name, entry: entry)
            }
            Button("Log again", systemImage: "arrow.clockwise") {
                context.insert(FoodEntry(slot: entry.slot, name: entry.name, source: entry.source,
                                         calories: entry.calories, protein: entry.protein,
                                         carbs: entry.carbs, fat: entry.fat))
            }
            Button("Delete", systemImage: "trash", role: .destructive) { context.delete(entry) }
        }
    }

    private func macroLine(_ entry: FoodEntry) -> String? {
        var parts: [String] = []
        if let cal = entry.calories { parts.append("\(cal) cal") }
        if let p = entry.protein { parts.append("\(p)g protein") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func sourceTag(_ source: MealSource) -> some View {
        Text(source.title)
            .font(.daily(.caption2).weight(.bold))
            .foregroundStyle(source.isHome ? Palette.foodText : Palette.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(source.isHome ? Palette.foodTint : Palette.card2, in: Capsule())
    }

    private func startLog(slot: MealSlot, source: MealSource) {
        let planned = plan(for: slot)
        let name = (planned != nil && planned?.isEatingOut == (source == .out)) ? (planned?.title ?? "") : ""
        draft = LogDraft(slot: slot, source: source, name: name == MealPlan.eatOut ? "" : name)
    }

    private var prepCard: some View {
        let meals = recipes.reduce(0) { $0 + $1.mealCount }
        return HStack(spacing: 14) {
            Image(systemName: "frying.pan.fill")
                .font(.daily(size: 18, weight: .semibold))
                .foregroundStyle(Palette.food)
                .frame(width: 44, height: 44)
                .background(Palette.card, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                SectionLabel(text: "Next prep block", color: Palette.foodText)
                Text("Sunday · \(MySchedule.prepStart.label) – \(MySchedule.prepEnd.label)")
                    .font(.daily(.headline).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                Text(recipes.isEmpty
                     ? "Add recipes in Groceries to plan what you'll cook."
                     : "Makes \(meals) meals from \(recipes.count) recipe\(recipes.count == 1 ? "" : "s").")
                    .font(.daily(.footnote))
                    .foregroundStyle(Palette.ink)
            }
            Spacer(minLength: 0)
        }
        .card(fill: Palette.foodTint)
    }
}

struct LogMealSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Recipe.createdAt) private var recipes: [Recipe]
    @Query(sort: \Restaurant.createdAt) private var restaurants: [Restaurant]
    @Query(sort: \FoodEntry.date, order: .reverse) private var allEntries: [FoodEntry]
    @State private var restaurantID: UUID?
    @State private var findingPlace = false
    /// The recipe picked below (by name) and how much of it you had, in its units.
    @State private var chosenRecipe: String?
    @State private var amount: Double = 1
    @State private var photo: Data?

    @State private var name = ""
    @State private var slot: MealSlot
    @State private var source: MealSource
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var estimating = false
    @State private var estimateNote: String?
    @State private var showTime = false
    @FocusState private var nameFocused: Bool

    private let entry: FoodEntry?
    @State private var time: Date

    init(draft: LogDraft) {
        entry = draft.entry
        _name = State(initialValue: draft.name)
        _slot = State(initialValue: draft.slot)
        _source = State(initialValue: draft.source)
        _time = State(initialValue: draft.entry?.date ?? Date())
        _restaurantID = State(initialValue: draft.entry?.restaurantID ?? draft.restaurantID)
        _photo = State(initialValue: draft.entry?.photo)
        if let e = draft.entry {
            _calories = State(initialValue: e.calories.map(String.init) ?? "")
            _protein = State(initialValue: e.protein.map(String.init) ?? "")
            _carbs = State(initialValue: e.carbs.map(String.init) ?? "")
            _fat = State(initialValue: e.fat.map(String.init) ?? "")
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    private func use(_ recipe: Recipe) {
        chosenRecipe = recipe.name
        amount = recipe.unitsPerMeal
        applyAmount(recipe)
    }

    private var selectedRecipe: Recipe? {
        chosenRecipe.flatMap { n in recipes.first { $0.name == n } }
    }

    /// Fills the name and nutrition for how much of the recipe you had.
    private func applyAmount(_ recipe: Recipe) {
        let n = recipe.nutrition(for: amount)
        let showAmount = recipe.hasCustomUnit || amount != 1
        name = showAmount ? "\(recipe.name) (\(recipe.amountLabel(amount)))" : recipe.name
        calories = n.calories.map(String.init) ?? ""
        protein = n.protein.map(String.init) ?? ""
        carbs = n.carbs.map(String.init) ?? ""
        fat = n.fat.map(String.init) ?? ""
    }

    private func amountRow(_ recipe: Recipe) -> some View {
        let step = recipe.hasCustomUnit && recipe.unitsPerMeal >= 2 ? 1.0 : 0.5
        return HStack(spacing: 10) {
            Text("How much")
                .font(.daily(.subheadline).weight(.semibold))
                .foregroundStyle(Palette.ink)
            Spacer()
            amountButton("minus", enabled: amount > step) {
                amount = max(step, amount - step)
                applyAmount(recipe)
            }
            Text(recipe.amountLabel(amount))
                .font(.daily(.subheadline).weight(.bold).monospacedDigit())
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 96)
                .contentTransition(.numericText())
            amountButton("plus", enabled: true) {
                amount += step
                applyAmount(recipe)
            }
        }
        .sensoryFeedback(.selection, trigger: amount)
    }

    private func amountButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.daily(size: 13, weight: .heavy))
                .foregroundStyle(Palette.ink)
                .frame(width: 34, height: 34)
                .background(Palette.card2, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func estimate() {
        estimating = true
        estimateNote = nil
        let description = trimmedName
        let picture = photo.flatMap(ImageTools.forAI)
        let place = source == .out ? restaurants.first(where: { $0.id == restaurantID })?.name : nil
        Task {
            do {
                let result = try await RecipeAI.estimate(meal: description, photo: picture, place: place)
                withAnimation(.snappy) {
                    if trimmedName.isEmpty, let suggested = result.name, !suggested.isEmpty {
                        name = suggested
                    }
                    calories = String(Int(result.calories.rounded()))
                    protein = String(Int(result.protein.rounded()))
                    carbs = String(Int(result.carbs.rounded()))
                    fat = String(Int(result.fat.rounded()))
                    estimateNote = result.note
                }
            } catch {
                estimateNote = error.localizedDescription
            }
            estimating = false
        }
    }

    var body: some View { gatedBody.aiGate() }

    @ViewBuilder private var gatedBody: some View {
        DetailSheetLayout {
            DetailHero(background: BlockCategory.food.hero, symbol: source.isHome ? "fork.knife" : "takeoutbag.and.cup.and.straw.fill",
                       iconColor: source.isHome ? Palette.food : Palette.work,
                       timeText: slot.title + " · " + time.formatted(date: .omitted, time: .shortened),
                       onClose: { dismiss() },
                       trailing: {
                           // A clear Save, not a faint checkmark.
                           Button("Save", action: save)
                               .font(.daily(.headline))
                               .foregroundStyle(Palette.ink)
                               .padding(.horizontal, 18)
                               .frame(height: 46)
                               .background(Palette.heroPill, in: Capsule())
                               .buttonStyle(.plain)
                               .disabled(trimmedName.isEmpty)
                               .opacity(trimmedName.isEmpty ? 0.5 : 1)
                       }, title: {
                           TextField("", text: $name,
                                     prompt: Text(source == .out ? "Where / what?" : "What did you eat?")
                                        .foregroundStyle(Palette.heroOn.opacity(0.5)),
                                     axis: .vertical)
                               .lineLimit(1...3)
                               .focused($nameFocused)
                       })
        } content: {
            DetailCard {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "Meal")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MealSlot.allCases) { s in
                                ChoiceChip(title: s.title, symbol: s.symbol, isOn: slot == s, tint: Palette.food) {
                                    slot = s
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 14)
                DetailDivider().padding(.leading, -44)
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "Where from")
                    HStack(spacing: 8) {
                        ForEach(MealSource.allCases) { s in
                            ChoiceChip(title: s.title, isOn: source == s, tint: s.isHome ? Palette.food : Palette.gym) {
                                source = s
                            }
                        }
                    }
                }
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                DetailDivider().padding(.leading, -44)
                DetailExpandableRow(symbol: "clock.fill", tint: Palette.food,
                                    title: time.formatted(date: .abbreviated, time: .shortened),
                                    value: Calendar.current.isDateInToday(time) ? "Today" : nil,
                                    expanded: $showTime) {
                    DatePicker("When", selection: $time)
                        .wheelDatePickerStyle()
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }
            }

            if source == .out {
                placeCard
            }

            if source != .out && !recipes.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "From your recipes")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recipes) { recipe in
                                ChoiceChip(title: recipe.name, isOn: chosenRecipe == recipe.name, tint: Palette.food) {
                                    withAnimation(.snappy) { use(recipe) }
                                }
                            }
                        }
                    }
                    if let recipe = selectedRecipe {
                        amountRow(recipe)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }

            nutritionCard

            photoCard

            if let entry {
                DetailDeleteButton(title: "Delete this meal") {
                    context.delete(entry)
                    dismiss()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if entry == nil { saveBar }
        }
        .onAppear {
            if entry == nil, calories.isEmpty, let match = recipes.first(where: { $0.name == name }) {
                use(match)
            }
            // No keyboard on open: the meal, place and recipe choices stay visible, and a recipe is one tap.
        }
    }

    /// Always-visible Save at the bottom, with what this meal does for today's protein.
    private var saveBar: some View {
        let addProtein = Int(protein) ?? 0
        let todaySoFar = allEntries.filter { Calendar.current.isDate($0.date, inSameDayAs: time) }
            .compactMap(\.protein).reduce(0, +)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                if addProtein > 0 {
                    Text("+\(addProtein)g protein")
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.ink)
                    Text("\(todaySoFar + addProtein) of \(MySchedule.proteinGoal)g after this")
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.muted)
                } else {
                    Text(trimmedName.isEmpty ? "Name it or pick a recipe" : slot.title + " · " + time.formatted(date: .omitted, time: .shortened))
                        .font(.daily(.subheadline).weight(.semibold))
                        .foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 0)
            Button(action: save) {
                Text("Save " + slot.title.lowercased())
                    .font(.daily(.headline))
                    .foregroundStyle(Palette.onAccent)
                    .padding(.horizontal, 22)
                    .frame(height: 50)
                    .background(Palette.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(trimmedName.isEmpty)
            .opacity(trimmedName.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Palette.card)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private var nutritionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Nutrition")
                Spacer()
                if AIOffer.isShown {
                    Button {
                        estimate()
                    } label: {
                        HStack(spacing: 6) {
                            if estimating {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(estimating ? "Estimating…" : "Estimate")
                        }
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.foodText)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Palette.foodTint, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(estimating || !canEstimate)
                    .opacity(canEstimate ? 1 : 0.5)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                macroField("Calories", unit: "cal", text: $calories)
                macroField("Protein", unit: "g", text: $protein)
                macroField("Carbs", unit: "g", text: $carbs)
                macroField("Fat", unit: "g", text: $fat)
            }
            Text(estimateNote ?? estimateHint)
                .font(.daily(.footnote))
                .foregroundStyle(Palette.muted)
        }
        .padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var canEstimate: Bool { !trimmedName.isEmpty || photo != nil }

    private var estimateHint: String {
        photo != nil
            ? "Estimates use your photo for what's on the plate and how much."
            : "Describe it or add a photo for a better estimate, e.g. \"chicken burrito bowl, white rice, black beans, guac\"."
    }

    /// A new photo on a meal with no numbers yet: estimate from it right away.
    private func photoAdded() {
        guard calories.isEmpty, !estimating, Keychain.hasKey else { return }
        estimate()
    }

    private func macroField(_ title: String, unit: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.daily(.caption).weight(.semibold))
                .foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                TextField("—", text: text)
                    .platformKeyboard(.numberPad)
                    .font(.daily(size: 22, weight: .heavy))
                    .foregroundStyle(Palette.ink)
                Text(unit)
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func save() {
        let trimmed = trimmedName
        guard !trimmed.isEmpty else { return }
        if let entry {
            entry.name = trimmed
            entry.slotRaw = slot.rawValue
            entry.sourceRaw = source.rawValue
            entry.date = time
            entry.calories = Int(calories)
            entry.protein = Int(protein)
            entry.carbs = Int(carbs)
            entry.fat = Int(fat)
            entry.restaurantID = source == .out ? restaurantID : nil
            entry.photo = photo
        } else {
            let new = FoodEntry(date: time, slot: slot, name: trimmed, source: source,
                                calories: Int(calories), protein: Int(protein),
                                carbs: Int(carbs), fat: Int(fat))
            new.restaurantID = source == .out ? restaurantID : nil
            new.photo = photo
            context.insert(new)
        }
        dismiss()
    }

    // MARK: Photo

    private var photoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Photo")
            if let photo {
                PhotoThumbnail(data: photo, maxPixel: 1000)
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button {
                            withAnimation { self.photo = nil }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.daily(size: 12, weight: .bold))
                                .foregroundStyle(Palette.ink)
                                .frame(width: 30, height: 30)
                                .background(Palette.card.opacity(0.92), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .accessibilityLabel("Remove photo")
                    }
            } else {
                PhotoSourceButtons(tint: Palette.food, compact: true) { data in
                    withAnimation(.snappy) { photo = data }
                    photoAdded()
                }
                Text("Shows up in your journal" + (source == .out ? " and on the restaurant's page." : "."))
                    .font(.daily(.footnote))
                    .foregroundStyle(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: Where you ate

    /// Places you've been, most recent first, then the rest.
    private var recentPlaces: [Restaurant] {
        var seen = Set<UUID>()
        var ordered: [Restaurant] = []
        for e in allEntries {
            if let id = e.restaurantID, !seen.contains(id), let r = restaurants.first(where: { $0.id == id }) {
                seen.insert(id)
                ordered.append(r)
            }
        }
        for r in restaurants.reversed() where !seen.contains(r.id) && !r.wantToTry { ordered.append(r) }
        if let id = restaurantID, let chosen = restaurants.first(where: { $0.id == id }) {
            ordered.removeAll { $0.id == id }
            ordered.insert(chosen, at: 0)
        }
        return Array(ordered.prefix(10))
    }

    private func choosePlace(_ r: Restaurant) {
        let previous = restaurants.first { $0.id == restaurantID }?.name
        if restaurantID == r.id {
            restaurantID = nil
            return
        }
        restaurantID = r.id
        if trimmedName.isEmpty || trimmedName == previous { name = r.name }
    }

    private var placeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Restaurant")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ChoiceChip(title: "Find a place", symbol: "magnifyingglass", isOn: false, tint: Palette.gym) {
                        findingPlace = true
                    }
                    ForEach(recentPlaces) { r in
                        ChoiceChip(title: r.name, isOn: restaurantID == r.id, tint: Palette.gym) {
                            withAnimation(.snappy) { choosePlace(r) }
                        }
                    }
                }
            }
            Text(restaurantID == nil
                 ? "Link it to a place to build your restaurant list."
                 : "Counts as a visit. Rank the place from Food → Restaurants.")
                .font(.daily(.footnote))
                .foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .sheet(isPresented: $findingPlace) {
            RestaurantSearchSheet(title: "Where did you eat?") { place in
                let r = RestaurantStore.findOrCreate(place, in: restaurants, context: context)
                restaurantID = nil
                choosePlace(r)
            }
        }
    }
}

struct GoalBar: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.idle)
                Capsule().fill(progress > 1.1 ? Palette.gym : color)
                    .frame(width: geo.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 4)
    }
}
