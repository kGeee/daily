#if os(iOS)
import SwiftUI
import SwiftData

/// Paste, type or scan a recipe.
struct OneAddRecipePage: View {
    @Environment(\.modelContext) private var context
    @State private var text = ""
    @State private var typing = false
    @State private var scanning = false
    @State private var picking = false
    @State private var importing: ImportDraft?
    /// What a scan found; the importer opens once the scan sheet has closed.
    @State private var scanned: String?
    /// A meal that was turned into a recipe; its page opens once the list has closed.
    @State private var made: Recipe?
    @State private var opened: Recipe?
    @State private var startedAt = Date()
    @FocusState private var focused: Bool

    private struct ImportDraft: Identifiable {
        let id = UUID()
        var link: String
        var text: String
    }

    /// Reading a link or a photo is done by AI. Builds without it only show the ways that work.
    private var canImport: Bool { Keychain.hasKey }

    var body: some View {
        OnePage("Add a recipe") {
            if canImport { composer }
            ways
            if canImport {
                OneNote("You can also send a video to Daily from the share button in TikTok or Instagram.")
                    .padding(.horizontal, 4)
            }
        }
        .navigationDestination(item: $opened) { recipe in OneRecipePage(recipe: recipe) }
        .sheet(isPresented: $typing, onDismiss: openNewest) { AddRecipeSheet(recipe: nil) }
        .sheet(item: $importing, onDismiss: openNewest) { draft in
            ImportRecipeView(link: draft.link, text: draft.text, autoRun: true).aiGate()
        }
        .sheet(isPresented: $scanning, onDismiss: {
            guard let found = scanned else { return }
            scanned = nil
            startedAt = Date()
            importing = ImportDraft(link: "", text: found)
        }) {
            OneScanRecipeSheet { scanned = $0 }
        }
        .sheet(isPresented: $picking, onDismiss: {
            opened = made
            made = nil
        }) {
            OneRecipeFromMealSheet { made = $0 }
        }
    }

    private var composer: some View {
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            TextField("", text: $text, prompt: Text("Paste a link or the recipe").foregroundStyle(Palette.muted), axis: .vertical)
                .font(.daily(size: 21, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2...8)
                .focused($focused)
                .noAutocapitalization()
                .autocorrectionDisabled()
                .frame(minHeight: 64, alignment: .topLeading)
                .accessibilityLabel("Link or recipe")
            HStack {
                Text("TikTok, Instagram or any site").font(.daily(size: 14)).foregroundStyle(Palette.muted)
                Spacer(minLength: 8)
                Button("Add") { addPasted() }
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

    private var ways: some View {
        OneCard {
            Button {
                startedAt = Date()
                typing = true
            } label: {
                OneRow("Type it in", detail: "Name, ingredients, steps", symbol: "pencil")
            }
            if canImport {
                OneDivider()
                Button { scanning = true } label: {
                    OneRow("Scan a page", detail: "Reads a photo of a recipe", symbol: "camera")
                }
            }
            OneDivider()
            Button { picking = true } label: {
                OneRow("From something you ate", detail: "Turns a meal into a recipe", symbol: "fork.knife")
            }
        }
        .buttonStyle(.plain)
    }

    private func addPasted() {
        let parts = OneFood.pasted(text)
        focused = false
        startedAt = Date()
        importing = ImportDraft(link: parts.link, text: parts.text)
    }

    /// Opens the recipe that was just saved. Closing a sheet without saving leaves you here.
    private func openNewest() {
        var newest = FetchDescriptor<Recipe>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        newest.fetchLimit = 1
        guard let recipe = (try? context.fetch(newest))?.first, recipe.createdAt >= startedAt else { return }
        text = ""
        opened = recipe
    }
}

/// Takes or picks a photo of a recipe and reads the words in it on the phone.
struct OneScanRecipeSheet: View {
    let onText: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reading = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                OneSheetHeader("Scan a page", detail: "Get the ingredients and the steps in the picture. A screenshot works too.")
                if reading {
                    HStack(spacing: 10) {
                        ProgressView()
                        OneNote("Reading the page")
                    }
                    .frame(minHeight: 44)
                } else {
                    PhotoSourceButtons(tint: Palette.food, onPhoto: { data in read(data) })
                }
                if let problem { OneNote(problem) }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func read(_ data: Data) {
        reading = true
        problem = nil
        Task {
            var found = ""
            if let image = ImageTools.cgImage(from: data) { found = await ScreenshotText.recognize(in: image) }
            reading = false
            if found.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problem = "There are no words to read in that picture. Try again a little closer, in good light."
            } else {
                onText(found)
                dismiss()
            }
        }
    }
}

/// Meals you logged that aren't recipes yet. Picking one saves it with the numbers you logged.
struct OneRecipeFromMealSheet: View {
    let onMade: (Recipe) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \FoodEntry.date, order: .reverse) private var food: [FoodEntry]
    @Query private var recipes: [Recipe]

    var body: some View {
        let meals = OneFood.withoutRecipe(food, recipes: recipes)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OneSheetHeader("Something you ate", detail: meals.isEmpty
                    ? "Meals you log show up here, so you can keep one as a recipe."
                    : "Pick one to save it. You can add the ingredients and steps after.")
                if !meals.isEmpty {
                    OneCard {
                        ForEach(meals) { meal in
                            if meal !== meals.first { OneDivider() }
                            Button { save(meal) } label: { row(meal) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private func row(_ meal: FoodEntry) -> some View {
        let day = meal.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let numbers = OneFood.nutritionLine(protein: meal.protein, calories: meal.calories)
        return OneRow(meal.name, detail: numbers.isEmpty ? day : day + ", " + numbers) {
            OneDish(name: meal.name)
        } trail: {
            OneChevron()
        }
    }

    private func save(_ meal: FoodEntry) {
        let recipe = OneFood.recipe(from: meal)
        context.insert(recipe)
        onMade(recipe)
        dismiss()
    }
}
#endif
