import SwiftUI
import SwiftData

// MARK: - The card in Groceries

/// What's at home right now (fridge, freezer, pantry, leftovers), most urgent first,
/// with the AI tools that cook from it.
struct KitchenCard: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FridgeItem.addedAt) private var items: [FridgeItem]

    @State private var newName = ""
    @State private var newPlace: FridgePlace = .fridge
    @State private var newLeftover = false
    @State private var showAll = false
    @State private var showScan = false
    @State private var showIdeas = false
    @State private var showChain = false

    private static let collapsedCount = 6

    var body: some View {
        let sorted = Fridge.sorted(items)
        let shown = showAll ? sorted : Array(sorted.prefix(Self.collapsedCount))
        let urgent = sorted.filter { Fridge.status(of: $0) <= .soon }.count

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(text: "In your kitchen")
                Spacer()
                if urgent > 0 {
                    Text("\(urgent) to use soon")
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.gymText)
                } else if !items.isEmpty {
                    Text("\(items.count) item\(items.count == 1 ? "" : "s")")
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.muted)
                }
            }

            addRow

            if items.isEmpty {
                Text("Add what you have, put away checked groceries, or snap a photo of your fridge. Then get ideas that use it up.")
                    .font(.daily(.subheadline))
                    .foregroundStyle(Palette.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(shown) { item in
                FridgeItemRow(item: item)
            }
            if sorted.count > Self.collapsedCount {
                Button(showAll ? "Show less" : "Show all \(sorted.count)") {
                    withAnimation(.snappy) { showAll.toggle() }
                }
                .font(.daily(.footnote).weight(.bold))
                .foregroundStyle(Palette.foodText)
            }

            if AIOffer.isShown {
                HStack(spacing: 10) {
                    toolButton("Ideas from my kitchen", symbol: "sparkles", enabled: !items.isEmpty && Keychain.hasKey) {
                        showIdeas = true
                    }
                    toolButton("Leftover chain", symbol: "arrow.triangle.2.circlepath", enabled: Keychain.hasKey) {
                        showChain = true
                    }
                }
                .padding(.top, 4)
            }

            if AIOffer.isShown {
                Button {
                    showScan = true
                } label: {
                    Label("Snap your fridge to fill this in", systemImage: "camera.fill")
                        .font(.daily(.footnote).weight(.bold))
                        .foregroundStyle(Keychain.hasKey ? Palette.foodText : Palette.faint)
                }
                .buttonStyle(.plain)
                .disabled(!Keychain.hasKey)
            }

            if AIOffer.isShown && !Keychain.hasKey {
                Text("Ideas, leftover plans and photo reading need an Anthropic key (Settings → AI).")
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.faint)
            }
        }
        .card()
        .sheet(isPresented: $showScan) { FridgeScanSheet() }
        .sheet(isPresented: $showIdeas) { FridgeIdeasSheet() }
        .sheet(isPresented: $showChain) { LeftoverChainSheet() }
    }

    private var addRow: some View {
        HStack(spacing: 8) {
            TextField(newLeftover ? "Leftover (e.g. half the chili)" : "Add what you have", text: $newName)
                .submitLabel(.done)
                .onSubmit(add)
            Menu {
                ForEach(FridgePlace.allCases) { place in
                    Button(place.title, systemImage: place.symbol) { newPlace = place }
                }
                Divider()
                Toggle("Leftover", systemImage: "takeoutbag.and.cup.and.straw", isOn: $newLeftover)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: newLeftover ? "takeoutbag.and.cup.and.straw.fill" : newPlace.symbol)
                    Image(systemName: "chevron.up.chevron.down").font(.daily(size: 9, weight: .bold))
                }
                .font(.daily(.caption).weight(.bold))
                .foregroundStyle(Palette.foodText)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Palette.foodTint, in: Capsule())
            }
            .accessibilityLabel("Where it is: \(newLeftover ? "leftover" : newPlace.title)")
            Button(action: add) {
                Image(systemName: "plus")
                    .font(.daily(size: 13, weight: .heavy))
                    .foregroundStyle(Palette.onAccent)
                    .frame(width: 30, height: 30)
                    .background(Palette.food, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(trimmed.isEmpty)
            .opacity(trimmed.isEmpty ? 0.45 : 1)
            .accessibilityLabel("Add to kitchen")
        }
        .font(.daily(.subheadline))
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 48)
        .background(Palette.card2, in: Capsule())
    }

    private var trimmed: String { newName.trimmingCharacters(in: .whitespaces) }

    private func add() {
        guard !trimmed.isEmpty else { return }
        let parsed = GroceryParser.parse(trimmed)
        withAnimation(.snappy) {
            context.insert(FridgeItem(name: parsed.name, quantity: parsed.quantity,
                                      place: newLeftover ? .fridge : newPlace, isLeftover: newLeftover))
        }
        newName = ""
        newLeftover = false
    }

    private func toolButton(_ title: String, symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.daily(size: 14, weight: .bold))
                    .foregroundStyle(Palette.onAccent)
                    .frame(width: 30, height: 30)
                    .background(Palette.food, in: Circle())
                Text(title)
                    .font(.daily(.subheadline).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}

/// One thing at home. Tap for: used it up, move it, give it more days.
struct FridgeItemRow: View {
    @Environment(\.modelContext) private var context
    @Bindable var item: FridgeItem

    var body: some View {
        let status = Fridge.status(of: item)
        Menu {
            Button("Used it up", systemImage: "checkmark.circle") {
                withAnimation(.snappy) { context.delete(item) }
            }
            ForEach(FridgePlace.allCases.filter { $0 != item.place }) { place in
                Button("Move to \(place.title.lowercased())", systemImage: place.symbol) {
                    item.place = place
                    item.useBy = Fridge.defaultUseBy(name: item.name, place: place, isLeftover: item.isLeftover, from: .now)
                }
            }
            Button("Good for 2 more days", systemImage: "calendar.badge.plus") {
                let base = max(item.useBy ?? .now, Calendar.current.startOfDay(for: .now))
                item.useBy = Calendar.current.date(byAdding: .day, value: 2, to: base)
            }
            Button(item.isLeftover ? "Not a leftover" : "Mark as leftover",
                   systemImage: "takeoutbag.and.cup.and.straw") {
                item.isLeftover.toggle()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.isLeftover ? "takeoutbag.and.cup.and.straw.fill" : item.place.symbol)
                    .font(.daily(size: 12, weight: .semibold))
                    .foregroundStyle(item.isLeftover ? Palette.general : Palette.food)
                    .frame(width: 28, height: 28)
                    .background(item.isLeftover ? Palette.generalTint : Palette.foodTint, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.daily(.subheadline).weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    let detail = [item.quantity, item.isLeftover && !item.note.isEmpty ? "from " + item.note : item.note]
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.daily(.caption))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let label = status.label {
                    Text(label)
                        .font(.daily(.caption2).weight(.heavy))
                        .foregroundStyle(status <= .today ? Palette.focusText : Palette.gymText)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(status <= .today ? Palette.focusTint : Palette.gymTint, in: Capsule())
                } else if item.isLeftover {
                    Text("Leftover")
                        .font(.daily(.caption2).weight(.heavy))
                        .foregroundStyle(Palette.general)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Palette.generalTint, in: Capsule())
                }
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Shared helpers for saving AI dishes

enum KitchenSaver {
    /// Saves a dish as a recipe unless one with that name already exists. Returns the recipe.
    @discardableResult
    static func saveRecipe(name: String, servings: Double?, ingredients: [String], steps: [String], note: String,
                           existing: [Recipe], context: ModelContext) -> Recipe {
        if let found = existing.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return found
        }
        let recipe = Recipe(name: name, servings: max(1, Int((servings ?? 2).rounded())), slot: .dinner,
                            note: note, ingredients: ingredients.joined(separator: "\n"))
        recipe.stepsRaw = steps.joined(separator: "\n")
        context.insert(recipe)
        return recipe
    }

    /// Adds groceries you don't already have at home or on the open list. Returns how many were added.
    @discardableResult
    static func addGroceries(_ list: [(name: String, quantity: String, section: String?)], trip: Int,
                             stock: [FridgeItem], groceries: [GroceryItem], context: ModelContext) -> Int {
        let open = groceries.filter { !$0.isDone }.map(\.name)
        let names = Fridge.toBuy(list.map(\.name), stock: stock.map(\.name), alreadyListed: open)
        var added = 0
        for name in names {
            guard let entry = list.first(where: { $0.name == name }) else { continue }
            let section = entry.section.flatMap { GroceriesSection.sections.contains($0) ? $0 : nil }
                ?? GroceryParser.section(for: name)
            context.insert(GroceryItem(name: name, quantity: entry.quantity, section: section, trip: trip))
            added += 1
        }
        return added
    }
}

// MARK: - Snap your fridge

struct FridgeScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var items: [FridgeItem]

    @State private var photo: Data?
    @State private var working = false
    @State private var errorText: String?
    @State private var found: [FridgeScan.Item] = []
    @State private var picked: Set<String> = []

    var body: some View { gatedBody.aiGate() }

    @ViewBuilder private var gatedBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let photo {
                        PhotoThumbnail(data: photo, maxPixel: 1000)
                            .frame(height: 220)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else {
                        VStack(spacing: 14) {
                            Image(systemName: "refrigerator.fill")
                                .font(.daily(size: 28, weight: .semibold))
                                .foregroundStyle(Palette.food)
                                .frame(width: 64, height: 64)
                                .background(Palette.foodTint, in: Circle())
                            Text("Open the fridge, freezer or pantry and take a photo. You'll pick what to keep.")
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.muted)
                                .multilineTextAlignment(.center)
                            PhotoSourceButtons(tint: Palette.food) { data in
                                photo = data
                                Task { await scan(data) }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .card()
                    }

                    if working {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Looking at what you've got…")
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                    }

                    if !found.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionLabel(text: "Found \(found.count)")
                            ForEach(found) { item in
                                Button {
                                    if picked.contains(item.id) { picked.remove(item.id) } else { picked.insert(item.id) }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: picked.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.daily(.title3))
                                            .foregroundStyle(picked.contains(item.id) ? Palette.food : Palette.idle)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.name)
                                                .font(.daily(.subheadline).weight(.semibold))
                                                .foregroundStyle(Palette.ink)
                                            Text([item.quantity ?? "", place(of: item).title].filter { !$0.isEmpty }.joined(separator: " · "))
                                                .font(.daily(.caption))
                                                .foregroundStyle(Palette.muted)
                                        }
                                        Spacer()
                                        if Fridge.have(item.name, in: items.map(\.name)) {
                                            Text("Already listed")
                                                .font(.daily(.caption2).weight(.bold))
                                                .foregroundStyle(Palette.faint)
                                        }
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .card()

                        Button("Take another photo") {
                            photo = nil
                            found = []
                            picked = []
                        }
                        .font(.daily(.footnote).weight(.bold))
                        .foregroundStyle(Palette.foodText)
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.daily(.footnote))
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(16)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("Snap your kitchen")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(picked.isEmpty ? "Add" : "Add \(picked.count)", action: save)
                        .disabled(picked.isEmpty)
                }
            }
        }
    }

    private func place(of item: FridgeScan.Item) -> FridgePlace {
        FridgePlace(rawValue: item.place ?? "") ?? .fridge
    }

    private func scan(_ data: Data) async {
        working = true
        errorText = nil
        defer { working = false }
        do {
            let result = try await FridgeAI.scan(photo: data)
            found = result.items
            let stock = items.map(\.name)
            picked = Set(result.items.filter { !Fridge.have($0.name, in: stock) }.map(\.id))
            if found.isEmpty { errorText = "Couldn't make out any food. Try a closer, brighter photo." }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save() {
        for item in found where picked.contains(item.id) {
            let name = item.name
            let leftover = name.lowercased().contains("leftover")
            context.insert(FridgeItem(name: name, quantity: item.quantity ?? "", place: place(of: item), isLeftover: leftover))
        }
        dismiss()
    }
}

// MARK: - Ideas from my kitchen

struct FridgeIdeasSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var items: [FridgeItem]
    @Query private var recipes: [Recipe]
    @Query private var groceries: [GroceryItem]

    @State private var wish = ""
    @State private var working = false
    @State private var errorText: String?
    @State private var ideas: [FridgeIdeas.Idea] = []
    @State private var saved: Set<String> = []
    @State private var listed: Set<String> = []

    var body: some View { gatedBody.aiGate() }

    @ViewBuilder private var gatedBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Cooking from \(items.count) thing\(items.count == 1 ? "" : "s") at home, using what needs using first.")
                            .font(.daily(.subheadline))
                            .foregroundStyle(Palette.muted)
                        TextField("In the mood for… (optional)", text: $wish)
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(Palette.card2, in: Capsule())
                        DetailPrimaryButton(title: ideas.isEmpty ? "Get ideas" : "Different ideas", symbol: "sparkles",
                                            fill: Palette.food) {
                            Task { await load() }
                        }
                        .disabled(working)
                    }
                    .card()

                    if working {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Thinking about dinner…")
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                    }
                    if let errorText {
                        Text(errorText).font(.daily(.footnote)).foregroundStyle(Palette.danger)
                    }

                    ForEach(ideas) { idea in
                        ideaCard(idea)
                    }
                }
                .padding(16)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("Ideas from my kitchen")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func ideaCard(_ idea: FridgeIdeas.Idea) -> some View {
        let missing = idea.missing ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(idea.name)
                    .font(.daily(.headline))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if let minutes = idea.minutes, minutes > 0 {
                    Label("\(Int(minutes)) min", systemImage: "clock")
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.muted)
                }
            }
            Text(idea.why)
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !idea.uses.isEmpty {
                Text("Uses " + idea.uses.joined(separator: ", "))
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.foodText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !missing.isEmpty {
                Text("Need " + missing.joined(separator: ", "))
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.gymText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Recipe") {
                RecipeText(ingredients: idea.ingredients, steps: idea.steps)
            }
            .font(.daily(.subheadline).weight(.semibold))
            .tint(Palette.foodText)
            HStack(spacing: 8) {
                smallButton(saved.contains(idea.id) ? "Saved" : "Save recipe",
                            symbol: saved.contains(idea.id) ? "checkmark" : "book.closed.fill",
                            done: saved.contains(idea.id)) {
                    KitchenSaver.saveRecipe(name: idea.name, servings: idea.servings, ingredients: idea.ingredients,
                                            steps: idea.steps, note: idea.why, existing: recipes, context: context)
                    saved.insert(idea.id)
                }
                if !missing.isEmpty {
                    smallButton(listed.contains(idea.id) ? "On the list" : "Add \(missing.count) to list",
                                symbol: listed.contains(idea.id) ? "checkmark" : "cart.fill",
                                done: listed.contains(idea.id)) {
                        let list: [(name: String, quantity: String, section: String?)] = missing.map { line in
                            let parsed = GroceryParser.parse(line)
                            return (name: parsed.name, quantity: parsed.quantity, section: String?.none)
                        }
                        KitchenSaver.addGroceries(list, trip: 1, stock: items, groceries: groceries, context: context)
                        listed.insert(idea.id)
                    }
                }
            }
        }
        .card()
    }

    private func load() async {
        working = true
        errorText = nil
        defer { working = false }
        do {
            ideas = try await FridgeAI.ideas(stock: Fridge.describe(items), wish: wish).ideas
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Leftover chain

struct LeftoverChainSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var items: [FridgeItem]
    @Query private var recipes: [Recipe]
    @Query private var groceries: [GroceryItem]
    @Query private var plans: [MealPlan]

    @State private var days = 4
    @State private var servings = 2
    @State private var startsTomorrow = false
    @State private var wish = ""
    @State private var trip = 1
    @State private var working = false
    @State private var errorText: String?
    @State private var chain: LeftoverChain?
    @State private var groceriesAdded: Int?
    @State private var planned = false

    private var startDay: Date {
        let today = Calendar.current.startOfDay(for: .now)
        return startsTomorrow ? Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today : today
    }

    private func date(for index: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: index, to: startDay) ?? startDay
    }

    var body: some View { gatedBody.aiGate() }

    @ViewBuilder private var gatedBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    setupCard
                    if working {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Planning a week that builds on itself…")
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                    }
                    if let errorText {
                        Text(errorText).font(.daily(.footnote)).foregroundStyle(Palette.danger)
                    }
                    if let chain {
                        Text(chain.summary)
                            .font(.daily(.headline))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        groceriesCard(chain)
                        ForEach(Array(chain.days.enumerated()), id: \.offset) { index, day in
                            dayCard(day, index: index, isLast: index == chain.days.count - 1)
                        }
                        DetailPrimaryButton(title: planned ? "Dinners planned" : "Plan these dinners",
                                            symbol: planned ? "checkmark" : "calendar.badge.plus",
                                            fill: Palette.food) {
                            apply(chain)
                        }
                        .disabled(planned)
                        Text("Saves each dish as a recipe and puts it on that night's dinner in your meal plan.")
                            .font(.daily(.caption))
                            .foregroundStyle(Palette.faint)
                    }
                }
                .padding(16)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("Leftover chain")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Buy a few versatile things, cook a base early, and turn the extras into new dishes as the week goes on. Uses what's already in your kitchen first.")
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            PillSegment([3, 4, 5, 7], selection: $days) { "\($0) nights" }
            HStack {
                Text("Servings")
                    .font(.daily(.subheadline).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Stepper("\(servings)", value: $servings, in: 1...6)
                    .fixedSize()
            }
            PillSegment([false, true], selection: $startsTomorrow) { $0 ? "Start tomorrow" : "Start today" }
            TextField("Preferences (optional, e.g. no pork, one vegetarian night)", text: $wish, axis: .vertical)
                .padding(12)
                .background(Palette.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            DetailPrimaryButton(title: chain == nil ? "Plan it" : "Try another plan", symbol: "sparkles",
                                fill: Palette.food) {
                Task { await load() }
            }
            .disabled(working)
        }
        .card()
    }

    private func groceriesCard(_ chain: LeftoverChain) -> some View {
        let stock = items.map(\.name)
        let toBuy = Set(Fridge.toBuy(chain.groceries.map(\.name), stock: stock))
        let buy = chain.groceries.filter { toBuy.contains($0.name) }
        let have = chain.groceries.filter { !toBuy.contains($0.name) }
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Shopping · \(buy.count) to buy")
            ForEach(buy) { g in
                HStack {
                    Text(g.name).font(.daily(.subheadline).weight(.semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    Text(g.quantity ?? "").font(.daily(.caption)).foregroundStyle(Palette.muted)
                }
            }
            if !have.isEmpty {
                Text("Already home: " + have.map(\.name).joined(separator: ", "))
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.foodText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !buy.isEmpty {
                PillSegment([1, 2], selection: $trip) { $0 == 1 ? "Trip 1 · Sun" : "Trip 2 · Wed" }
                    .padding(.top, 4)
                Button {
                    groceriesAdded = KitchenSaver.addGroceries(
                        buy.map { (name: $0.name, quantity: $0.quantity ?? "", section: $0.section) },
                        trip: trip, stock: items, groceries: groceries, context: context)
                } label: {
                    Label(groceriesAdded.map { "Added \($0) to the list" } ?? "Add to shopping list",
                          systemImage: groceriesAdded == nil ? "cart.fill" : "checkmark")
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.foodText)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(groceriesAdded != nil)
            }
        }
        .card()
    }

    private func dayCard(_ day: LeftoverChain.Day, index: Int, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(date(for: index).formatted(.dateTime.weekday(.wide)).uppercased())
                    .font(.daily(.caption).weight(.heavy))
                    .tracking(0.7)
                    .foregroundStyle(Palette.foodText)
                Spacer()
                if let minutes = day.minutes, minutes > 0 {
                    Label("\(Int(minutes)) min", systemImage: "clock")
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.muted)
                }
            }
            Text(day.dish)
                .font(.daily(.headline))
                .foregroundStyle(Palette.ink)
            Text(day.cook)
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let from = day.usesLeftover, !from.isEmpty {
                Label("Uses " + from, systemImage: "arrow.turn.down.right")
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.general)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Palette.generalTint, in: Capsule())
            }
            if let save = day.saveForLater, !save.isEmpty, !isLast {
                Label("Set aside: " + save, systemImage: "takeoutbag.and.cup.and.straw.fill")
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.foodText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Recipe") {
                RecipeText(ingredients: day.ingredients, steps: day.steps)
            }
            .font(.daily(.subheadline).weight(.semibold))
            .tint(Palette.foodText)
        }
        .card()
    }

    private func load() async {
        working = true
        errorText = nil
        defer { working = false }
        do {
            chain = try await FridgeAI.chain(stock: Fridge.describe(items), days: days, servings: servings, wish: wish)
            groceriesAdded = nil
            planned = false
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func apply(_ chain: LeftoverChain) {
        var known = recipes
        for (index, day) in chain.days.enumerated() {
            var notes: [String] = []
            if let from = day.usesLeftover, !from.isEmpty { notes.append("Uses \(from).") }
            if let keep = day.saveForLater, !keep.isEmpty { notes.append("Set aside: \(keep).") }
            let note = notes.joined(separator: " ")
            let recipe = KitchenSaver.saveRecipe(name: day.dish, servings: day.servings ?? Double(servings),
                                                 ingredients: day.ingredients, steps: day.steps, note: note,
                                                 existing: known, context: context)
            if !known.contains(where: { $0 === recipe }) { known.append(recipe) }
            let key = DayKey.of(date(for: index))
            if let plan = plans.first(where: { $0.dayKey == key && $0.slot == .dinner }) {
                plan.title = day.dish
            } else {
                context.insert(MealPlan(dayKey: key, slot: .dinner, title: day.dish))
            }
        }
        planned = true
    }
}

/// Ingredients and steps for an AI dish, shown inside a disclosure.
private struct RecipeText: View {
    let ingredients: [String]
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(ingredients.enumerated()), id: \.offset) { _, line in
                Text("• " + line)
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                Text("\(i + 1). " + step)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
        }
        .font(.daily(.subheadline))
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
    }
}

/// A small pill button used on idea cards.
private func smallButton(_ title: String, symbol: String, done: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Label(title, systemImage: symbol)
            .font(.daily(.footnote).weight(.bold))
            .foregroundStyle(done ? Palette.muted : Palette.foodText)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(done ? Palette.card2 : Palette.foodTint, in: Capsule())
    }
    .buttonStyle(.plain)
    .disabled(done)
}
