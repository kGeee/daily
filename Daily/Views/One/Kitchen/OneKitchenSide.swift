#if os(iOS)
import SwiftUI
import SwiftData

/// What's at home, by where it is. In "Clear out" a tap marks what's gone instead of opening it.
struct OneKitchenSide: View {
    let data: OneData
    @Binding var sweeping: Bool
    /// What's marked as gone.
    @Binding var gone: Set<PersistentIdentifier>
    @Binding var toast: OneToast?
    let open: (FridgeItem) -> Void

    @Environment(\.modelContext) private var context
    @State private var scanning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ForEach(FridgePlace.allCases) { place in
                let items = Fridge.sorted(data.stock.filter { $0.place == place }, now: data.now)
                if !items.isEmpty { group(place, items) }
            }
            if !sweeping { addCard.padding(.top, data.stock.isEmpty ? 0 : 10) }
        }
        .sheet(isPresented: $scanning) { FridgeScanSheet() }
    }

    // MARK: Top

    @ViewBuilder private var header: some View {
        if data.stock.isEmpty {
            title("Nothing at home yet")
            OneNote("Say what you have, and it stays off your grocery list.").padding(.bottom, 4)
        } else {
            HStack(spacing: 8) {
                title(sweeping ? "Tap what’s gone" : OnePlan.counted(data.stock.count, "thing at home", "things at home"))
                Spacer(minLength: 8)
                if sweeping {
                    Button(allGone ? "None of it" : "All of it") {
                        gone = allGone ? [] : Set(data.stock.map { $0.persistentModelID })
                    }
                    .buttonStyle(SpotPillStyle(fill: Palette.card, ink: Palette.ink))
                } else {
                    Button("Clear out") { startSweep() }
                        .buttonStyle(SpotPillStyle(fill: Palette.ink, ink: Palette.bg))
                }
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 28, weight: .bold))
            .tracking(-0.7)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var allGone: Bool { data.stock.allSatisfy { gone.contains($0.persistentModelID) } }

    private func startSweep() {
        // Things added a moment ago get their lasting id when they're saved.
        try? context.save()
        withAnimation(.snappy) {
            gone = []
            sweeping = true
        }
    }

    // MARK: Rows

    private func group(_ place: FridgePlace, _ items: [FridgeItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            OneLabel(place.title)
            OneCard {
                ForEach(items) { item in
                    if item.persistentModelID != items.first?.persistentModelID { OneDivider() }
                    row(item)
                }
            }
        }
        .padding(.top, 6)
    }

    private func row(_ item: FridgeItem) -> some View {
        let marked = sweeping && gone.contains(item.persistentModelID)
        return Button { tap(item) } label: {
            HStack(spacing: 13) {
                if sweeping { OneCheck(on: marked, color: Palette.ink) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.daily(size: 17, weight: .bold))
                        .strikethrough(marked)
                        .foregroundStyle(marked ? Palette.muted : Palette.ink)
                    Text(PantryMatch.detail(item, now: data.now))
                        .font(.daily(size: 14))
                        .foregroundStyle(Palette.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                OneLevelDots(level: item.level)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(marked ? .isSelected : [])
    }

    private func tap(_ item: FridgeItem) {
        guard sweeping else {
            open(item)
            return
        }
        let id = item.persistentModelID
        if gone.contains(id) { gone.remove(id) } else { gone.insert(id) }
    }

    // MARK: Adding

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            OneCard {
                OneKitchenField("Add what’s at home") { add($0) }
                if Keychain.hasKey {
                    OneDivider()
                    Button { scanning = true } label: {
                        OneRow("Take a photo of your kitchen", detail: "Daily reads what’s there and you pick",
                               symbol: "camera")
                    }
                    .buttonStyle(.plain)
                }
            }
            OneNote("Put commas between things: eggs, rice, 2 lb chicken.").padding(.horizontal, 4)
        }
    }

    private func add(_ text: String) {
        let items = PantryMatch.stocked(from: text)
        guard !items.isEmpty else { return }
        let words = "Added " + OnePlan.counted(items.count, "thing", "things") + " to your kitchen"
        withAnimation(.snappy) {
            toast = OneToast(words, undo: PantryMatch.addToKitchen(items, stock: data.stock, context: context))
        }
    }
}

/// Two bars: both for plenty, one for some, none for gone.
struct OneLevelDots: View {
    let level: FridgeLevel
    /// "Some" is orange in the list, where it's a hint to buy more.
    var someColor: Color = Palette.gym

    var body: some View {
        HStack(spacing: 4) {
            bar(level == .plenty ? Palette.food : (level == .some ? someColor : Palette.idle))
            bar(level == .plenty ? Palette.food : Palette.idle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.title)
    }

    private func bar(_ color: Color) -> some View {
        Capsule().fill(color).frame(width: 20, height: 9)
    }
}

/// What a tap in the item sheet asks for. The page does it once the sheet has closed, so the sheet
/// never shows something that was just deleted.
enum OneKitchenStep {
    case level(FridgeLevel)
    case freeze
    case thaw
    case later
    case buyMore
    case recipe(Recipe)
}

/// One thing at home: how much is left, what it's for, and what else to do with it.
struct OneKitchenItemSheet: View {
    let item: FridgeItem
    let now: Date
    /// The recipe that uses it, and the day it's planned.
    let recipe: Recipe?
    let planned: Date?
    let act: (OneKitchenStep) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OneSheetHeader(item.name, detail: detail)
                Text("How much is left?").font(.daily(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                HStack(spacing: 10) {
                    ForEach(FridgeLevel.allCases) { level in levelButton(level) }
                }
                if let recipe { recipeRow(recipe) }
                HStack(spacing: 8) {
                    if item.place == .freezer {
                        pill("Move to the fridge", .thaw)
                    } else {
                        pill("Freeze it", .freeze)
                    }
                    if !item.isLeftover { pill("Buy more", .buyMore) }
                }
                if item.useBy != nil {
                    OneQuietButton("Good for 2 more days") { choose(.later) }
                        .foregroundStyle(Palette.muted)
                        .padding(.leading, -12)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var detail: String {
        let words = PantryMatch.detail(item, now: now)
        if item.isLeftover || item.quantity.isEmpty { return words }
        return item.quantity + ". " + words
    }

    private func levelButton(_ level: FridgeLevel) -> some View {
        let on = item.level == level
        return Button { choose(.level(level)) } label: {
            VStack(spacing: 10) {
                OneLevelDots(level: level, someColor: Palette.food).accessibilityHidden(true)
                Text(level.title).font(.daily(size: 17, weight: .bold)).foregroundStyle(on ? Palette.bg : Palette.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 82)
            .background(on ? Palette.ink : Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func recipeRow(_ recipe: Recipe) -> some View {
        let from = item.isLeftover ? "From " : "Used in "
        return Button { choose(.recipe(recipe)) } label: {
            HStack(spacing: 13) {
                Image(systemName: "fork.knife").font(.daily(size: 18, weight: .semibold)).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(from + PantryMatch.mid(recipe.name)).font(.daily(size: 17, weight: .bold))
                    Text(recipeDetail).font(.daily(size: 14))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                OneChevron()
            }
            .foregroundStyle(Palette.foodText)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var recipeDetail: String {
        guard let planned else { return "Open the recipe" }
        let away = PantryMatch.days(from: now, to: planned)
        return away <= 0 ? "Planned for today" : "Planned for " + planned.formatted(.dateTime.weekday(.wide))
    }

    private func pill(_ title: String, _ step: OneKitchenStep) -> some View {
        Button(title) { choose(step) }
            .buttonStyle(SpotPillStyle(fill: Palette.card, ink: Palette.ink))
    }

    private func choose(_ step: OneKitchenStep) {
        act(step)
        dismiss()
    }
}
#endif
