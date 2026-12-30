#if os(iOS)
import SwiftUI
import SwiftData

/// The shopping list: quick checks first, then what to buy, then what was left off because it's at home.
/// Groceries and the last step of Plan the week both show it.
struct OneGroceryList: View {
    let data: OneData
    /// The planned meals this list is for.
    let dishes: [OnePlan.Dish]
    @Binding var toast: OneToast?

    @Environment(\.modelContext) private var context

    var body: some View {
        let needs = OnePlan.needs(for: dishes, recipes: data.recipes)
        let shop = PantryMatch.shop(needs: needs, groceries: data.groceries, stock: data.stock, now: data.now)
        VStack(alignment: .leading, spacing: 14) {
            if !shop.checks.isEmpty {
                OneCheckStack(checks: shop.checks) { check, yes in answer(check, yes) }
            }
            listCard(reasons: reasonNeeds, missing: shop.missing)
            if !shop.have.isEmpty { leftOff(shop.have) }
            emptyRecipesNote
        }
    }

    /// Every planned meal for the next weeks, so each thing on the list can say what it's for.
    private var reasonNeeds: [PantryMatch.Need] {
        let days = (0..<4).flatMap { OnePlan.week($0, data: data) }
        return OnePlan.needs(for: OnePlan.dishes(in: days, data: data), recipes: data.recipes)
    }

    // MARK: The list

    private func listCard(reasons: [PantryMatch.Need], missing: [PantryMatch.Need]) -> some View {
        let items = data.groceries
        let done = items.filter { $0.isDone }
        return OneCard {
            listHeader(open: items.count - done.count, isEmpty: items.isEmpty)
            if items.isEmpty {
                Text("Your list is empty.")
                    .font(.daily(size: 17))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 72)
            }
            ForEach(PantryMatch.sections(items), id: \.name) { group in
                OneLabel(group.name).padding(.top, 14).padding(.bottom, 7)
                ForEach(group.items) { item in
                    OneDivider()
                    row(item, reasons: reasons)
                }
            }
            OneDivider()
            if !missing.isEmpty { missingRow(missing) }
            OneKitchenField("Add something") { add($0) }
            if !done.isEmpty {
                Button("Put away what I bought") { putAway(done) }
                    .buttonStyle(SpotButtonStyle(fill: Palette.food, ink: Palette.onAccent))
                    .padding(.top, 6)
                    .padding(.bottom, 10)
            }
        }
    }

    private func listHeader(open: Int, isEmpty: Bool) -> some View {
        HStack {
            Text("\(open) to buy")
                .font(.daily(size: 21, weight: .bold))
                .tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if !isEmpty {
                OneQuietButton("Clear all") { clearAll() }.foregroundStyle(Palette.muted)
            }
        }
        .frame(minHeight: 54)
    }

    private func row(_ item: GroceryItem, reasons: [PantryMatch.Need]) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { item.isDone.toggle() }
        } label: {
            HStack(spacing: 13) {
                OneCheck(on: item.isDone)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.daily(size: 17, weight: .bold))
                        .strikethrough(item.isDone)
                        .foregroundStyle(item.isDone ? Palette.muted : Palette.ink)
                    if let why = detail(item, reasons: reasons) {
                        Text(why).font(.daily(size: 14)).foregroundStyle(Palette.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text(item.quantity)
                    .font(.daily(size: 15))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .frame(maxWidth: 110, alignment: .trailing)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: item.isDone)
        .accessibilityAddTraits(item.isDone ? .isSelected : [])
        .contextMenu {
            Button("Take it off the list", systemImage: "trash", role: .destructive) { remove(item) }
        }
    }

    /// The dishes it's for, else that there's some at home already.
    private func detail(_ item: GroceryItem, reasons: [PantryMatch.Need]) -> String? {
        if let dishes = PantryMatch.reason(for: item.name, in: reasons) { return dishes }
        guard !item.isDone, let home = PantryMatch.matches(item.name, in: data.stock, now: data.now).first,
              Fridge.status(of: home, now: data.now) != .expired else { return nil }
        return "You have some, " + PantryMatch.mid(PantryMatch.seen(home, now: data.now))
    }

    private func missingRow(_ missing: [PantryMatch.Need]) -> some View {
        let names = missing.map(\.name)
        let shown = names.count > 3 ? Array(names.prefix(2)) + ["\(names.count - 2) more"] : names
        let title = "Add " + OnePlan.counted(missing.count, "thing", "things") + " for your planned meals"
        return Button { addMissing(missing) } label: {
            OneRow(title, detail: PantryMatch.list(shown), lead: {
                OneIcon("cart", color: Palette.foodText, tint: Palette.foodTint)
            }, trail: { OneChevron() })
        }
        .buttonStyle(.plain)
    }

    // MARK: Left off

    private func leftOff(_ have: [PantryMatch.Have]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            OneTitle("Left off, you have it")
            OneCard {
                ForEach(have) { line in
                    if line.id != have.first?.id { OneDivider() }
                    OneRow(line.need.name, detail: PantryMatch.haveLine(line, now: data.now)) {
                        Button("Buy anyway") { buyAnyway(line) }
                            .buttonStyle(SpotPillStyle(fill: Palette.foodTint, ink: Palette.foodText))
                            .accessibilityLabel("Buy " + line.need.name + " anyway")
                    }
                }
            }
        }
    }

    /// Planned recipes with nothing to shop from.
    @ViewBuilder private var emptyRecipesNote: some View {
        let empty = OnePlan.cooks(for: dishes, recipes: data.recipes).filter { $0.lines.isEmpty }.map(\.title)
        if !empty.isEmpty {
            let ending = empty.count == 1 ? " has no ingredients saved, so this list leaves it out."
                : " have no ingredients saved, so this list leaves them out."
            OneNote(PantryMatch.list(empty) + ending)
        }
    }

    // MARK: Changes

    private func answer(_ check: PantryMatch.Check, _ yes: Bool) {
        withAnimation(.snappy) {
            if yes {
                let text = check.grocery == nil ? "Left off the list" : "Taken off the list"
                toast = OneToast(text, undo: PantryMatch.keep(check, context: context))
            } else {
                toast = OneToast("It’s on the list", undo: PantryMatch.buy(check, context: context))
            }
        }
    }

    private func clearAll() {
        let items = data.groceries
        let text = "Cleared " + OnePlan.counted(items.count, "thing", "things")
        withAnimation(.snappy) { toast = OneToast(text, undo: PantryMatch.clear(items, context: context)) }
    }

    private func remove(_ item: GroceryItem) {
        let text = item.name + ": off the list"
        withAnimation(.snappy) { toast = OneToast(text, undo: PantryMatch.clear([item], context: context)) }
    }

    private func putAway(_ done: [GroceryItem]) {
        let text = "Put away " + OnePlan.counted(done.count, "thing", "things")
        withAnimation(.snappy) {
            toast = OneToast(text, undo: PantryMatch.putAway(done, stock: data.stock, context: context))
        }
    }

    private func addMissing(_ missing: [PantryMatch.Need]) {
        withAnimation(.snappy) { toast = OneGroceryList.put(missing, context: context) }
    }

    private func buyAnyway(_ line: PantryMatch.Have) {
        withAnimation(.snappy) { toast = OneGroceryList.put([line.need], context: context) }
    }

    /// Adds things to the list and says so, with Undo.
    static func put(_ needs: [PantryMatch.Need], context: ModelContext) -> OneToast {
        let added = PantryMatch.add(needs, context: context)
        return OneToast("Added " + OnePlan.counted(added.count, "thing", "things") + " to your list") {
            for item in added where PantryMatch.isAlive(item) { context.delete(item) }
        }
    }

    private func add(_ text: String) {
        let open = data.groceries.filter { !$0.isDone }.map { Fridge.key($0.name) }
        var fresh: [PantryMatch.Need] = []
        for piece in PantryMatch.pieces(text) {
            let parsed = GroceryParser.parse(piece)
            guard !open.contains(Fridge.key(parsed.name)) else { continue }
            fresh.append(PantryMatch.Need(name: parsed.name, quantity: parsed.quantity,
                                           section: PantryMatch.section(for: parsed.name)))
        }
        withAnimation(.snappy) {
            toast = fresh.isEmpty ? OneToast("Already on your list") : OneGroceryList.put(fresh, context: context)
        }
    }
}

/// One question at a time about what's at home. Swipe right or tap Yes; left or No buys it.
private struct OneCheckStack: View {
    let checks: [PantryMatch.Check]
    let answer: (PantryMatch.Check, Bool) -> Void

    @GestureState private var drag: CGFloat = 0
    /// Stays true for a moment after a swipe, so the button under the finger doesn't answer too.
    @State private var swiping = false

    var body: some View {
        let behind = min(checks.count - 1, 2)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(OnePlan.counted(checks.count, "quick check", "quick checks") + " before you shop")
                    .font(.daily(size: 17, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("Swipe or tap").font(.daily(size: 14)).foregroundStyle(Palette.muted)
            }
            if let check = checks.first {
                checkCard(check)
                    .offset(x: drag)
                    .rotationEffect(.degrees(Double(drag) / 28))
                    .background {
                        ZStack {
                            if behind > 1 { layer(2) }
                            if behind > 0 { layer(1) }
                        }
                    }
                    .padding(.bottom, CGFloat(behind) * 11)
                    .simultaneousGesture(swipe(check))
                    .animation(.snappy, value: drag)
                    .id(check.id)
                    .transition(.opacity)
            }
        }
        // Out here, because the card itself is replaced after each answer.
        .onChange(of: drag) { _, now in moved(now) }
    }

    private func moved(_ distance: CGFloat) {
        if distance != 0 {
            swiping = true
        } else {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                swiping = false
            }
        }
    }

    private func tap(_ check: PantryMatch.Check, _ yes: Bool) {
        if !swiping { answer(check, yes) }
    }

    private func layer(_ depth: Int) -> some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(Palette.card)
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
            .padding(.horizontal, CGFloat(depth) * 12)
            .offset(y: CGFloat(depth) * 11)
            .accessibilityHidden(true)
    }

    private func checkCard(_ check: PantryMatch.Check) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(check.name)
                .font(.daily(size: 32, weight: .bold))
                .tracking(-0.8)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text(check.why)
                .font(.daily(size: 16))
                .foregroundStyle(Palette.muted)
                .padding(.top, 4)
            Text(check.question)
                .font(.daily(size: 19, weight: .bold))
                .padding(.top, 20)
                .padding(.bottom, 16)
            HStack(spacing: 10) {
                choice("No, buy it", fill: Palette.card2, ink: Palette.ink) { tap(check, false) }
                choice("Yes, have it", fill: Palette.foodTint, ink: Palette.foodText) { tap(check, true) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: Palette.scrim.opacity(0.08), radius: 12, y: 4)
    }

    private func choice(_ title: String, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.daily(size: 16, weight: .bold))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func swipe(_ check: PantryMatch.Check) -> some Gesture {
        DragGesture(minimumDistance: 24)
            .updating($drag) { value, state, _ in
                // Mostly up or down is scrolling the page.
                if abs(value.translation.width) > abs(value.translation.height) { state = value.translation.width }
            }
            .onEnded { value in
                let width = value.translation.width
                guard abs(width) > 110, abs(width) > abs(value.translation.height) else { return }
                answer(check, width > 0)
            }
    }
}

/// The add line at the bottom of a card. Takes several things with commas between them.
struct OneKitchenField: View {
    let prompt: String
    let add: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    init(_ prompt: String, add: @escaping (String) -> Void) {
        self.prompt = prompt
        self.add = add
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: "plus")
                .font(.daily(size: 16, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .font(.daily(size: 17))
                .foregroundStyle(Palette.ink)
                .submitLabel(.done)
                .focused($focused)
                .onSubmit(send)
            if !trimmed.isEmpty {
                Button("Add", action: send)
                    .buttonStyle(SpotPillStyle(fill: Palette.foodTint, ink: Palette.foodText))
            }
        }
        .frame(minHeight: 58)
    }

    /// Stays open for the next thing; Done on an empty line closes the keyboard.
    private func send() {
        let entry = trimmed
        focused = !entry.isEmpty
        guard !entry.isEmpty else { return }
        text = ""
        add(entry)
    }
}
#endif
