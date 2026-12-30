import SwiftUI
import SwiftData

/// Pick something else for a planned meal: leftovers, then recipes you can make with what's at home.
struct SwapMealSheet: View {
    let slot: MealSlot
    let day: Date
    /// "Log something else": the caller opens the log sheet once this one closes.
    let onLogOther: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var plans: [MealPlan]
    @Query(sort: \Recipe.createdAt) private var recipes: [Recipe]
    @Query private var stock: [FridgeItem]

    private var dayKey: String { DayKey.of(day) }
    private var plan: MealPlan? { plans.first { $0.dayKey == dayKey && $0.slot == slot } }

    private var options: [MealSwap.Option] {
        MealSwap.options(recipes: recipes.map { MealSwap.Source(name: $0.name, ingredients: $0.ingredients) },
                         stock: stock.map { MealSwap.Stock(name: $0.name, status: Fridge.status(of: $0), isLeftover: $0.isLeftover) })
    }

    var body: some View {
        let list = options
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("What you can make now")
                    .font(.daily(size: 26, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Text(list.isEmpty ? "Save a recipe and it shows up here." : "From your recipes and what’s in your kitchen")
                    .font(.daily(size: 15))
                    .foregroundStyle(Palette.muted)
                    .padding(.bottom, 4)
                ForEach(list.prefix(20)) { option in row(option) }
                otherRow("Eating out", symbol: "mappin.and.ellipse") { pick(MealPlan.eatOut) }
                otherRow("Log something else", symbol: "square.and.pencil") {
                    onLogOther()
                    dismiss()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private func row(_ option: MealSwap.Option) -> some View {
        let chosen = plan?.title == option.title
        return Button { pick(option.title) } label: {
            HStack(spacing: 13) {
                DishPicture(name: Leftovers.dish(from: option.title)).frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title).font(.daily(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                    Text(have(option))
                        .font(.daily(size: 14, weight: option.haveAll ? .bold : .regular))
                        .foregroundStyle(option.haveAll ? Palette.foodText : Palette.muted)
                    if let soon = option.useSoon, !option.isLeftover {
                        Text("Use the " + soon.lowercased() + " soon").font(.daily(size: 14)).foregroundStyle(Palette.muted)
                    }
                }
                Spacer(minLength: 0)
                if chosen {
                    Image(systemName: "checkmark").font(.daily(size: 17, weight: .bold)).foregroundStyle(Palette.food)
                }
            }
            .padding(10)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(chosen ? Palette.food : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func have(_ option: MealSwap.Option) -> String {
        if option.isLeftover { return "In your kitchen now" }
        if option.unknown { return "No ingredients saved" }
        switch option.missing.count {
        case 0: return "You have it all"
        case 1, 2: return "You need " + option.missing.joined(separator: " and ")
        default: return "You need \(option.missing.count) things"
        }
    }

    private func otherRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: symbol).font(.daily(size: 17, weight: .semibold)).frame(width: 58)
                Text(title).font(.daily(size: 17, weight: .bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.ink)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ title: String) {
        if let plan {
            plan.title = title
        } else {
            context.insert(MealPlan(dayKey: dayKey, slot: slot, title: title))
        }
        dismiss()
    }
}

/// A meal that was just logged from a recipe that makes more than one.
struct LeftoversDraft: Identifiable {
    let id = UUID()
    let entry: FoodEntry
    let recipe: Recipe
}

/// How many servings you made and ate. The rest goes to the kitchen and becomes tomorrow's lunch.
struct LeftoversSheet: View {
    let draft: LeftoversDraft
    let day: Date

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var plans: [MealPlan]
    @State private var made: Int
    @State private var ate = 1

    init(draft: LeftoversDraft, day: Date) {
        self.draft = draft
        self.day = day
        _made = State(initialValue: draft.recipe.mealCount)
    }

    private var left: Int { made - ate }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(draft.recipe.name).font(.daily(size: 26, weight: .bold)).foregroundStyle(Palette.ink)
            if let protein = nutrition.protein {
                Text("\(protein) g of protein logged").font(.daily(size: 15)).foregroundStyle(Palette.muted)
            }
            stepper("I made", value: $made, in: ate...max(12, draft.recipe.mealCount))
            stepper("I ate", value: $ate, in: 1...made)
            Button(left > 0 ? "Keep " + Leftovers.quantity(left) : "Nothing left") { keep() }
                .buttonStyle(SpotButtonStyle(fill: Palette.food, ink: Palette.onAccent))
                .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 28)
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private var nutrition: (calories: Int?, protein: Int?, carbs: Int?, fat: Int?) {
        draft.recipe.nutrition(for: draft.recipe.unitsPerMeal * Double(ate))
    }

    private func stepper(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(title).font(.daily(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                Spacer()
                Text(Leftovers.quantity(value.wrappedValue)).font(.daily(size: 17)).foregroundStyle(Palette.muted)
            }
        }
        .padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func keep() {
        let n = nutrition
        draft.entry.calories = n.calories
        draft.entry.protein = n.protein
        draft.entry.carbs = n.carbs
        draft.entry.fat = n.fat
        if left > 0 {
            let name = Leftovers.name(for: draft.recipe.name)
            context.insert(FridgeItem(name: name, quantity: Leftovers.quantity(left), isLeftover: true, note: draft.recipe.name))
            if let next = Calendar.current.date(byAdding: .day, value: 1, to: day) {
                let key = DayKey.of(next)
                // Never replaces a lunch you already planned.
                if !plans.contains(where: { $0.dayKey == key && $0.slot == .lunch }) {
                    context.insert(MealPlan(dayKey: key, slot: .lunch, title: name))
                }
            }
        }
        dismiss()
    }
}
