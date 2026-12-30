import SwiftUI
import SwiftData
import PhotosUI

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allRecipes: [Recipe]
    @Bindable var recipe: Recipe
    @State private var rating = false
    @State private var shareCard: Image?

    @State private var cooking = false
    @State private var editing = false
    @State private var estimating = false
    @State private var errorText: String?
    @State private var creator: CreatorRef?

    var body: some View { gatedBody.aiGate() }

    @ViewBuilder private var gatedBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.name)
                            .font(.daily(size: 28, weight: .heavy))
                            .foregroundStyle(Palette.ink)
                        Text(recipe.makesLine)
                            .font(.daily(.subheadline))
                            .foregroundStyle(Palette.muted)
                    }

                    RecipeCreditCard(recipe: recipe, moreCount: Creators.others(of: recipe, in: allRecipes).count) {
                        if let key = recipe.credit?.key { creator = CreatorRef(key: key) }
                    }

                    ratingCard

                    nutritionCard

                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel(text: "Ingredients")
                        if recipe.ingredients.isEmpty {
                            Text("None yet. Tap Edit to add them.")
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.faint)
                        }
                        ForEach(recipe.ingredients, id: \.self) { line in
                            Text("• " + line)
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.ink)
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Steps")
                        if recipe.steps.isEmpty {
                            Text("None yet. Tap Edit to add them, one per line.")
                                .font(.daily(.subheadline))
                                .foregroundStyle(Palette.faint)
                        }
                        ForEach(Array(recipe.steps.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(i + 1)")
                                    .font(.daily(.caption).weight(.heavy))
                                    .foregroundStyle(Palette.onAccent)
                                    .frame(width: 22, height: 22)
                                    .background(Palette.food, in: Circle())
                                Text(step)
                                    .font(.daily(.subheadline))
                                    .foregroundStyle(Palette.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .card()

                    if AIOffer.isShown {
                        RecipeMapCard(recipe: recipe)

                    }
                    if recipe.credit == nil, let url = URL(string: recipe.sourceURL), !recipe.sourceURL.isEmpty {
                        Link(destination: url) {
                            Label("Open original post", systemImage: "arrow.up.right.square")
                                .font(.daily(.subheadline).weight(.bold))
                                .foregroundStyle(Palette.commuteText)
                        }
                    }
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom) {
                // Stays put while you scroll the ingredients and steps.
                Button {
                    cooking = true
                } label: {
                    Label("Start cooking", systemImage: "play.fill")
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Palette.food, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .background(Palette.bg)
            }
            .background(Palette.bg.ignoresSafeArea())
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { editing = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if let shareCard {
                            ShareLink(item: shareCard, preview: SharePreview(recipe.name, image: shareCard)) {
                                Label("Share as a card", systemImage: "photo")
                            }
                        }
                        ShareLink(item: RecipeShare.text(for: recipe, score: score),
                                  subject: Text(recipe.name),
                                  preview: SharePreview(recipe.name)) {
                            Label("Share the recipe text", systemImage: "text.alignleft")
                        }
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .fullScreenSheet(isPresented: $cooking) {
                CookModeView(recipe: recipe)
            }
            .sheet(isPresented: $editing) {
                AddRecipeSheet(recipe: recipe)
            }
            .sheet(isPresented: $rating, onDismiss: renderCard) {
                RankRecipeSheet(recipe: recipe)
            }
            .onAppear(perform: renderCard)
            .sheet(item: $creator) { CreatorPageView(key: $0.key) }
        }
    }

    private var score: Double? { Ranking.scores(allRecipes)[ObjectIdentifier(recipe)] }

    /// The story-sized card for "Share as a card" (re-made after rating, so the score is current).
    private func renderCard() {
        shareCard = ShareCard.render(RecipeShareCard(name: recipe.name, makes: recipe.makesLine,
                                                     ingredients: recipe.ingredients, macros: recipe.macroLine,
                                                     score: score, feeling: recipe.ratedFeeling))
    }

    /// Your Beli-style rating, or a prompt to rate it.
    private var ratingCard: some View {
        Button {
            rating = true
        } label: {
            HStack(spacing: 12) {
                if recipe.ratedFeeling == nil {
                    Image(systemName: "star")
                        .font(.daily(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.food)
                        .frame(width: 44, height: 44)
                        .background(Palette.circle, in: Circle())
                } else {
                    ScoreBadge(score: score, feeling: recipe.ratedFeeling)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(ratingTitle)
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.ink)
                    Text(recipe.ratedFeeling == nil ? "Compare it with your other recipes" : "Tap to rate it again")
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.faint)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var ratingTitle: String {
        guard recipe.ratedFeeling != nil else { return "Rate this recipe" }
        let list = Ranking.list(allRecipes)
        let place = (list.firstIndex { $0 === recipe } ?? 0) + 1
        return "#\(place) of \(list.count) recipes"
    }

    private var nutritionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Per serving")
                Spacer()
                if estimating {
                    ProgressView()
                } else {
                    if AIOffer.isShown {
                        Button(recipe.hasNutrition ? "Re-estimate" : "Estimate with AI") { estimate() }
                            .font(.daily(.caption).weight(.bold))
                            .foregroundStyle(Palette.foodText)
                            .disabled(recipe.ingredients.isEmpty)
                    }
                }
            }
            if recipe.hasNutrition {
                HStack(spacing: 8) {
                    MacroTile(label: "Calories", value: recipe.caloriesPerServing.map { "\($0)" } ?? "—", color: Palette.ink)
                    MacroTile(label: "Protein", value: recipe.proteinPerServing.map { "\($0)g" } ?? "—", color: Palette.foodText)
                    MacroTile(label: "Carbs", value: recipe.carbsPerServing.map { "\($0)g" } ?? "—", color: Palette.commuteText)
                    MacroTile(label: "Fat", value: recipe.fatPerServing.map { "\($0)g" } ?? "—", color: Palette.gymText)
                }
                Text("Estimates. Logging this recipe as a meal fills these in.")
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
            } else {
                Text(recipe.ingredients.isEmpty
                     ? "Add ingredients, then estimate calories and macros."
                     : "No nutrition yet. Estimate it, or enter it under Edit.")
                    .font(.daily(.subheadline))
                    .foregroundStyle(Palette.faint)
            }
            if let errorText {
                Text(errorText)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.gymText)
            }
        }
        .card()
    }

    private func estimate() {
        estimating = true
        errorText = nil
        Task {
            do {
                let result = try await RecipeAI.estimate(recipe: recipe.name, servings: recipe.servings,
                                                         ingredients: recipe.ingredients)
                recipe.caloriesPerServing = Int(result.calories.rounded())
                recipe.proteinPerServing = Int(result.protein.rounded())
                recipe.carbsPerServing = Int(result.carbs.rounded())
                recipe.fatPerServing = Int(result.fat.rounded())
            } catch {
                errorText = error.localizedDescription
            }
            estimating = false
        }
    }
}

struct MacroTile: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.daily(.headline).weight(.heavy))
                .foregroundStyle(color)
            Text(label)
                .font(.daily(.caption2).weight(.bold))
                .foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Palette.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Import

struct ImportRecipeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var link = ""
    @State private var text = ""
    @State private var working = false
    @State private var status: String?
    @State private var parsed: ParsedRecipe?
    @State private var slot: MealSlot = .dinner
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var readingPhotos = false
    @State private var autoRun = false
    /// Who made it: found from the link/page/caption, editable in the preview.
    @State private var foundCredit: RecipeCredit?
    @State private var creditText = ""
    @State private var pageHandle: String?

    init(link: String = "", text: String = "", autoRun: Bool = false) {
        _link = State(initialValue: link)
        _text = State(initialValue: text)
        _autoRun = State(initialValue: autoRun)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !Keychain.hasKey {
                    Section {
                        Text(AIOffer.isShown ? "Importing uses Claude to read the post. Add your Anthropic API key in Commute → Settings first." : "Reading posts isn't available in this version of Daily. Add the recipe yourself with New recipe.")
                            .font(.daily(.footnote))
                            .foregroundStyle(Palette.gymText)
                    }
                }

                Section {
                    TextField("Instagram reel link", text: $link)
                        .platformKeyboard(.url)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                    Button {
                        pasteFromClipboard()
                    } label: {
                        Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                    }
                } header: {
                    Text("1 · The post")
                } footer: {
                    Text("In Instagram tap Share → Copy link, then paste here. The link is saved so you can rewatch.")
                }

                Section {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 8, matching: .images) {
                        HStack {
                            Label(readingPhotos ? "Reading screenshots…" : "Add screenshots", systemImage: "photo.on.rectangle")
                            Spacer()
                            if readingPhotos { ProgressView() }
                        }
                    }
                    .disabled(readingPhotos)
                    TextField("Or paste / type the recipe text here", text: $text, axis: .vertical)
                        .lineLimit(5...14)
                } header: {
                    Text("2 · The recipe text (if the link alone doesn't work)")
                } footer: {
                    Text("Instagram doesn't let you copy captions. Instead, open the caption (tap \"more\") and screenshot it, plus any frames of the video that show ingredients or steps. The text is read on your phone and added above. Leave this empty to try the link by itself.")
                }

                Section {
                    Button {
                        runImport()
                    } label: {
                        HStack {
                            Text(working ? "Reading recipe…" : "Read recipe")
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(working || (link.isEmpty && text.trimmingCharacters(in: .whitespaces).isEmpty))
                    if let status {
                        Text(status)
                            .font(.daily(.footnote))
                            .foregroundStyle(Palette.muted)
                    }
                }

                if let parsed {
                    Section("Preview") {
                        Text(parsed.name).font(.daily(.headline))
                        Text("Makes \(Int(parsed.servings ?? 1)) \(parsed.yieldUnit ?? "servings") · \(parsed.ingredients.count) ingredients · \(parsed.steps.count) steps")
                            .font(.daily(.subheadline))
                            .foregroundStyle(Palette.muted)
                        if let cal = parsed.calories {
                            Text("~\(Int(cal.rounded())) cal · \(Int((parsed.protein ?? 0).rounded()))g protein · \(Int((parsed.carbs ?? 0).rounded()))g carbs · \(Int((parsed.fat ?? 0).rounded()))g fat per serving")
                                .font(.daily(.subheadline))
                        }
                        HStack {
                            Image(systemName: (foundCredit?.platform ?? .instagram).symbol)
                                .foregroundStyle(Palette.food)
                            TextField("Who made it? @handle or name", text: $creditText)
                                .noAutocapitalization()
                                .autocorrectionDisabled()
                        }
                        Picker("For", selection: $slot) {
                            ForEach(MealSlot.allCases) { s in Text(s.title).tag(s) }
                        }
                        ForEach(parsed.ingredients, id: \.self) { Text("• " + $0).font(.daily(.footnote)) }
                    }
                }
            }
            .onChange(of: photoItems) { _, items in
                readScreenshots(items)
            }
            .task {
                if autoRun {
                    autoRun = false
                    runImport()
                }
            }
            .navigationTitle("Import recipe")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(parsed == nil)
                }
            }
        }
    }

    private func readScreenshots(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        readingPhotos = true
        Task {
            var chunks: [String] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = ImageTools.cgImage(from: data) {
                    let found = await ScreenshotText.recognize(in: image)
                    if !found.isEmpty { chunks.append(found) }
                }
            }
            let combined = chunks.joined(separator: "\n\n")
            if !combined.isEmpty {
                text = text.isEmpty ? combined : text + "\n\n" + combined
                status = "Read text from \(chunks.count) screenshot\(chunks.count == 1 ? "" : "s"). Tap Read recipe."
            } else {
                status = "Couldn't find text in those images."
            }
            photoItems = []
            readingPhotos = false
        }
    }

    private func pasteFromClipboard() {
        guard let pasted = Platform.pasteboardString() else { return }
        if let url = InstagramFetcher.firstURL(in: pasted) {
            link = url.absoluteString
            let remainder = pasted.replacingOccurrences(of: url.absoluteString, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if remainder.count > 20 { text = remainder }
        } else {
            text = pasted
        }
    }

    private func runImport() {
        working = true
        status = nil
        Task {
            var source = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if source.isEmpty, let url = URL(string: link.trimmingCharacters(in: .whitespaces)) {
                status = "Fetching the caption…"
                if let post = await InstagramFetcher.post(for: url) {
                    source = post.caption
                    text = post.caption
                    pageHandle = post.handle
                } else {
                    status = "Couldn't read the caption from Instagram. Copy the caption and paste it in step 2."
                    working = false
                    return
                }
            }
            do {
                status = "Reading the recipe…"
                let result = try await RecipeAI.parseRecipe(from: source)
                parsed = result
                foundCredit = RecipeCredits.credit(link: link, pageHandle: pageHandle, aiCreator: result.creator)
                creditText = foundCredit?.display ?? ""
                status = "Check it below, then tap Save."
            } catch {
                status = error.localizedDescription
            }
            working = false
        }
    }

    private func save() {
        guard let parsed else { return }
        let recipe = Recipe(name: parsed.name,
                            servings: max(1, Int((parsed.servings ?? 1).rounded())),
                            slot: slot,
                            note: parsed.note ?? "",
                            ingredients: parsed.ingredients.joined(separator: "\n"))
        recipe.stepsRaw = parsed.steps.joined(separator: "\n")
        recipe.caloriesPerServing = parsed.calories.map { Int($0.rounded()) }
        recipe.proteinPerServing = parsed.protein.map { Int($0.rounded()) }
        recipe.carbsPerServing = parsed.carbs.map { Int($0.rounded()) }
        recipe.fatPerServing = parsed.fat.map { Int($0.rounded()) }
        recipe.sourceURL = link.trimmingCharacters(in: .whitespaces)
        let typed = creditText.trimmingCharacters(in: .whitespaces)
        if let foundCredit, typed == foundCredit.display {
            recipe.credit = foundCredit
        } else if !typed.isEmpty {
            recipe.credit = RecipeCredits.credit(link: link, pageHandle: nil, aiCreator: typed)
        }
        let unit = (parsed.yieldUnit ?? "").trimmingCharacters(in: .whitespaces)
        if !unit.isEmpty && !["serving", "servings"].contains(unit.lowercased()) {
            recipe.yieldUnit = unit
            recipe.unitsPerMeal = max(parsed.unitsPerMeal ?? 1, 0.5)
        }
        context.insert(recipe)
        dismiss()
    }
}
