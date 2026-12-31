#if os(iOS)
import SwiftUI
import SwiftData

/// Log something you didn't plan.
struct OneLogPage: View {
    /// The meal it counts as. Nil guesses from the time.
    var slot: MealSlot? = nil

    @Environment(\.modelContext) private var context
    @Query private var restaurants: [Restaurant]
    @StateObject private var speech = SpeechRecognizer()
    @State private var text = ""
    @State private var draft: LogDraft?
    /// How many meals were logged when the sheet opened, to see whether you saved.
    @State private var countBefore = 0
    @State private var toast: OneToast?
    @FocusState private var focused: Bool

    var body: some View {
        OneScope { data in page(data) }
            .onChange(of: speech.transcript) { _, new in
                if speech.isListening { text = new }
            }
            .onDisappear {
                if speech.isListening { speech.stop() }
            }
            .sheet(item: $draft, onDismiss: afterSheet) { draft in LogMealSheet(draft: draft) }
            .oneToast($toast)
    }

    private func page(_ data: OneData) -> some View {
        let usuals = OneFood.usuals(data.food, now: data.now)

        return OnePage("Log something else") {
            composer(data)
            if !usuals.isEmpty {
                OneTitle("You have these a lot")
                list(usuals, now: data.now)
            } else if !data.recipes.isEmpty {
                OneTitle("From your recipes")
                list(data.recipes.suffix(5).reversed().map { OneFood.usual(from: $0) }, now: data.now)
            }
            OneTitle("Eating out")
            OneCard {
                NavigationLink { OneEatingOutPage(slot: slot) } label: {
                    OneRow("Pick a place", detail: restaurants.isEmpty ? "Save where you go" : "\(restaurants.count) you’ve saved",
                           symbol: "mappin.and.ellipse")
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Typing it

    private func composer(_ data: OneData) -> some View {
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            TextField("", text: $text, prompt: Text("What did you eat?").foregroundStyle(Palette.muted), axis: .vertical)
                .font(.daily(size: 21, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2...6)
                .focused($focused)
                .frame(minHeight: 64, alignment: .topLeading)
                .accessibilityLabel("What did you eat")
            if let problem = speech.errorText { OneNote(problem) }
            HStack(spacing: 8) {
                roundButton(speech.isListening ? "stop.fill" : "mic", on: speech.isListening,
                            label: speech.isListening ? "Stop listening" : "Say it") { listen() }
                roundButton("camera", on: false, label: "Log with a photo") { openSheet(data.now) }
                Spacer(minLength: 8)
                Button("Log it") { logTyped(data) }
                    .buttonStyle(SpotPillStyle(fill: Palette.ink, ink: Palette.bg))
                    .disabled(empty)
                    .opacity(empty ? 0.4 : 1)
            }
        }
        .padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    private func roundButton(_ symbol: String, on: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.daily(size: 17, weight: .semibold))
                .foregroundStyle(on ? Palette.onAccent : Palette.ink)
                .frame(width: 44, height: 44)
                .background(on ? Palette.food : Palette.card2, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func listen() {
        focused = false
        // What's typed already stays in front of what you say.
        if !speech.isListening { speech.transcript = text }
        speech.toggle()
    }

    private func meal(at now: Date) -> MealSlot { slot ?? MealSlot.suggested(at: now) }

    /// A saved recipe or something you had before is logged right away. Anything new opens the full log
    /// with its name filled in, for the amount and the numbers.
    private func logTyped(_ data: OneData) {
        if speech.isListening { speech.stop() }
        focused = false
        if let known = OneFood.match(text, recipes: data.recipes, food: data.food) {
            log(known, now: data.now)
            text = ""
        } else {
            openSheet(data.now)
        }
    }

    private func openSheet(_ now: Date) {
        if speech.isListening { speech.stop() }
        focused = false
        countBefore = loggedCount()
        draft = LogDraft(slot: meal(at: now), source: .cooked, name: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func afterSheet() {
        guard loggedCount() > countBefore else { return }
        text = ""
        toast = OneToast("Logged")
    }

    private func loggedCount() -> Int { (try? context.fetchCount(FetchDescriptor<FoodEntry>())) ?? 0 }

    // MARK: One tap

    private func list(_ usuals: [OneFood.Usual], now: Date) -> some View {
        OneCard {
            ForEach(usuals) { usual in
                if usual.id != usuals.first?.id { OneDivider() }
                OneRow(usual.name, detail: OneFood.nutritionLine(protein: usual.protein, calories: usual.calories)) {
                    OneDish(name: usual.name)
                } trail: {
                    Button("Log") { log(usual, now: now) }
                        .buttonStyle(SpotPillStyle(fill: Palette.foodTint, ink: Palette.foodText))
                        .accessibilityLabel("Log " + usual.name)
                }
            }
        }
    }

    private func log(_ usual: OneFood.Usual, now: Date) {
        let slot = meal(at: now)
        let entry = OneFood.entry(from: usual, slot: slot, at: Date())
        context.insert(entry)
        let place = slot == .snack ? "a snack" : slot.rawValue
        toast = OneToast(usual.name + " logged as " + place) {
            if PantryMatch.isAlive(entry) { context.delete(entry) }
        }
    }
}
#endif
