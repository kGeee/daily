#if os(iOS)
import SwiftUI
import SwiftData

/// Groceries and Kitchen, with the switch between them.
struct OneGroceriesPage: View {
    enum Side: String, CaseIterable, Identifiable {
        case groceries, kitchen
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }
    var start: Side = .groceries

    @Environment(\.modelContext) private var context
    @State private var side: Side
    @State private var toast: OneToast?
    @State private var sweeping = false
    @State private var gone: Set<PersistentIdentifier> = []
    @State private var opened: FridgeItem?
    /// What the item sheet asked for, done once it has closed.
    @State private var afterSheet: (() -> Void)?
    @State private var pushed: Recipe?

    init(start: Side = .groceries) {
        self.start = start
        _side = State(initialValue: start)
    }

    var body: some View {
        OneScope { data in page(data) }
            .navigationDestination(item: $pushed) { recipe in OneRecipePage(recipe: recipe) }
    }

    private func page(_ data: OneData) -> some View {
        OnePage(side.title) {
            switch side {
            case .groceries: groceries(data)
            case .kitchen:
                OneKitchenSide(data: data, sweeping: $sweeping, gone: $gone, toast: $toast) { opened = $0 }
            }
        } action: {
            if side == .kitchen, sweeping { sweepButton(data) }
        }
        .toolbar {
            ToolbarItem(placement: .principal) { sideSwitch }
        }
        .oneToast($toast)
        .sheet(item: $opened, onDismiss: runAfterSheet) { item in itemSheet(for: item, data) }
    }

    private var sideSwitch: some View {
        HStack(spacing: 0) {
            ForEach(Side.allCases) { option in
                let on = option == side
                Button { show(option) } label: {
                    Text(option.title)
                        .font(.daily(size: 15, weight: .bold))
                        .foregroundStyle(on ? Palette.ink : Palette.muted)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(on ? Palette.card : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.line, in: Capsule())
        .fixedSize()
    }

    private func show(_ option: Side) {
        withAnimation(.snappy) {
            side = option
            sweeping = false
            gone = []
        }
    }

    // MARK: Groceries

    @ViewBuilder
    private func groceries(_ data: OneData) -> some View {
        let days = OnePlan.week(0, data: data) + OnePlan.week(1, data: data)
        let dishes = OnePlan.dishes(in: days, data: data)
        if let title = OnePlan.listTitle(dishes, data: data) {
            OneNote(title)
        }
        OneGroceryList(data: data, dishes: dishes, toast: $toast)
    }

    // MARK: Clear out

    private func sweepButton(_ data: OneData) -> some View {
        let items = data.stock.filter { gone.contains($0.persistentModelID) }
        return Button(items.isEmpty ? "Done" : "Clear \(items.count)") { clear(items) }
            .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
    }

    private func clear(_ items: [FridgeItem]) {
        withAnimation(.snappy) {
            if !items.isEmpty {
                let text = "Cleared " + OnePlan.counted(items.count, "thing", "things")
                toast = OneToast(text, undo: PantryMatch.clear(items, context: context))
            }
            sweeping = false
            gone = []
        }
    }

    // MARK: One item

    private func itemSheet(for item: FridgeItem, _ data: OneData) -> some View {
        let found = use(of: item, data)
        return OneKitchenItemSheet(item: item, now: data.now, recipe: found.recipe, planned: found.day) { step in
            afterSheet = { withAnimation(.snappy) { run(step, on: item, data) } }
        }
    }

    private func runAfterSheet() {
        let next = afterSheet
        afterSheet = nil
        next?()
    }

    /// The first planned dish that uses it, else any saved recipe that does.
    private func use(of item: FridgeItem, _ data: OneData) -> (recipe: Recipe?, day: Date?) {
        if item.isLeftover { return (recipe: data.recipe(for: item.name), day: nil) }
        let days = OnePlan.week(0, data: data) + OnePlan.week(1, data: data)
        for dish in OnePlan.dishes(in: days, data: data) {
            if let recipe = data.recipe(for: dish.title), PantryMatch.uses(item, in: recipe) {
                return (recipe: recipe, day: dish.day)
            }
        }
        return (recipe: data.recipes.first { PantryMatch.uses(item, in: $0) }, day: nil)
    }

    private func run(_ step: OneKitchenStep, on item: FridgeItem, _ data: OneData) {
        let name = item.name
        switch step {
        case .level(.gone):
            toast = OneToast(name + ": out of the kitchen", undo: PantryMatch.clear([item], context: context))
        case .level(let level):
            let undo = PantryMatch.change(item) { changed in
                changed.level = level
                changed.checkedAt = Date()
                if level == .plenty, changed.note.hasPrefix(PantryMatch.usedPrefix) { changed.note = "" }
            }
            toast = OneToast(name + (level == .plenty ? ": plenty left" : ": some left"), undo: undo)
        case .freeze:
            toast = OneToast(name + ": moved to the freezer", undo: PantryMatch.move(item, to: .freezer))
        case .thaw:
            toast = OneToast(name + ": moved to the fridge", undo: PantryMatch.move(item, to: .fridge))
        case .later:
            toast = OneToast(name + ": good for 2 more days", undo: PantryMatch.extend(item))
        case .buyMore:
            let undo = PantryMatch.buyMore(item, groceries: data.groceries, context: context)
            toast = OneToast(name + (undo == nil ? ": already on your list" : ": on your list"), undo: undo)
        case .recipe(let recipe):
            pushed = recipe
        }
    }
}
#endif
