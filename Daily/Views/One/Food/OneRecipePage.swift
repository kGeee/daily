#if os(iOS)
import SwiftUI
import SwiftData

/// One recipe: what you need, the steps, start cooking.
struct OneRecipePage: View {
    let recipe: Recipe

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var editing = false
    @State private var rating = false
    @State private var details = false
    @State private var creator: CreatorRef?
    @State private var askDelete = false
    /// Set before the recipe is deleted, so the page stops reading it.
    @State private var gone = false
    @State private var shareCard: Image?
    @State private var toast: OneToast?

    var body: some View {
        Group {
            if gone {
                Palette.bg.ignoresSafeArea()
            } else {
                OneScope { data in page(data) }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { editing = true } label: { OneFoodBarIcon(symbol: "pencil") }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Edit")
                        }
                    }
                    .sheet(isPresented: $editing) { AddRecipeSheet(recipe: recipe) }
                    .sheet(isPresented: $rating) { RankRecipeSheet(recipe: recipe) }
                    .sheet(isPresented: $details) { RecipeDetailView(recipe: recipe) }
                    .sheet(item: $creator) { ref in CreatorPageView(key: ref.key) }
            }
        }
    }

    private func page(_ data: OneData) -> some View {
        let score = Ranking.scores(data.recipes)[ObjectIdentifier(recipe)]

        return OnePage("") {
            top
            needs(data)
            steps
            more(data, score: score)
        } action: {
            bigButton
        }
        .oneToast($toast)
        .onAppear { renderCard(score) }
        .onChange(of: score) { _, new in renderCard(new) }
        .onChange(of: editing) { _, open in
            if !open { renderCard(score) }
        }
        .confirmationDialog("Delete this recipe?", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete(from: data.recipes) }
        } message: {
            Text("Meals you already logged stay.")
        }
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 6) {
            DishPicture(name: recipe.name)
                .frame(maxWidth: .infinity)
                .frame(height: 180)
                .padding(.bottom, 8)
            Text(recipe.name)
                .font(.daily(size: 34, weight: .bold))
                .tracking(-1)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            OneNote(OneFood.about(recipe))
        }
    }

    // MARK: What you need

    @ViewBuilder
    private func needs(_ data: OneData) -> some View {
        let lines = recipe.ingredients
        let states = lines.map { PantryMatch.state(of: $0, stock: data.stock, groceries: data.groceries, now: data.now) }
        let missing = states.filter { $0 == .missing }.count
        OneTitle("What you need") {
            if missing > 0 {
                Button { addMissing(data) } label: {
                    Text("Add \(missing) to the list").frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        if lines.isEmpty {
            OneNote("No ingredients saved yet. Add them with the pencil, one per line.")
        } else {
            OneCard {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if index > 0 { OneDivider() }
                    need(line, states[index])
                }
            }
        }
    }

    private func need(_ line: String, _ state: PantryMatch.State) -> some View {
        var home = false
        let words: String
        switch state {
        case .have(let text):
            home = true
            words = text
        case .onList: words = "On your list"
        case .missing: words = "Not at home"
        }
        return OneRow(line, detail: words) {
            OneCheck(on: home)
        } trail: {
            EmptyView()
        }
        .accessibilityElement(children: .combine)
    }

    private func addMissing(_ data: OneData) {
        let start = Date()
        let count = PantryMatch.addMissing(recipe, stock: data.stock, groceries: data.groceries, context: context)
        guard count > 0 else {
            toast = OneToast("Already on your list")
            return
        }
        let all = (try? context.fetch(FetchDescriptor<GroceryItem>())) ?? []
        let added = all.filter { $0.createdAt >= start }
        toast = OneToast(count == 1 ? "1 thing added to your list" : "\(count) things added to your list") {
            for item in added where PantryMatch.isAlive(item) { context.delete(item) }
        }
    }

    // MARK: Steps

    @ViewBuilder
    private var steps: some View {
        let list = recipe.steps.map(OneFood.step)
        OneTitle("Steps")
        if list.isEmpty {
            OneNote("No steps yet. Add them, one per line, and Daily walks you through them.")
        } else {
            OneCard {
                ForEach(Array(list.enumerated()), id: \.offset) { index, step in
                    if index > 0 { OneDivider() }
                    stepRow(index + 1, step)
                }
            }
        }
    }

    private func stepRow(_ number: Int, _ step: OneFood.Step) -> some View {
        // A step that's one long sentence reads better as plain text.
        let plain = step.detail.isEmpty && step.title.count > 48
        return HStack(alignment: .top, spacing: 13) {
            Text("\(number)")
                .font(.daily(size: 20, weight: .bold))
                .foregroundStyle(Palette.muted)
                .frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title).font(.daily(size: plain ? 16 : 17, weight: plain ? .regular : .bold))
                if !step.detail.isEmpty {
                    Text(step.detail).font(.daily(size: 15)).foregroundStyle(Palette.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var bigButton: some View {
        if recipe.steps.isEmpty {
            Button("Add the steps") { editing = true }
                .buttonStyle(SpotButtonStyle(fill: Palette.food, ink: Palette.onAccent))
        } else {
            NavigationLink { OneCookPage(recipe: recipe) } label: { Text("Start cooking") }
                .buttonStyle(SpotButtonStyle(fill: Palette.food, ink: Palette.onAccent))
        }
    }

    // MARK: More

    private func more(_ data: OneData, score: Double?) -> some View {
        OneCard {
            Menu {
                Button(recipe.ratedFeeling == nil ? "Rate it" : "Rate it again", systemImage: "star") { rating = true }
                shareLinks(score)
                sourceLinks
                Button("Nutrition and cooking map", systemImage: "square.grid.2x2") { details = true }
                Button("Delete recipe", systemImage: "trash", role: .destructive) { askDelete = true }
            } label: {
                OneRow("More", detail: moreLine(data, score: score), lead: { OneIcon("ellipsis") }, trail: { OneChevron() })
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    private func moreLine(_ data: OneData, score: Double?) -> String {
        guard let score else { return "Rate it, share it" }
        let list = Ranking.list(data.recipes)
        let place = (list.firstIndex { $0 === recipe } ?? 0) + 1
        return "You gave it \(String(format: "%.1f", score)), number \(place) of \(list.count)"
    }

    @ViewBuilder
    private func shareLinks(_ score: Double?) -> some View {
        if let shareCard {
            ShareLink(item: shareCard, preview: SharePreview(recipe.name, image: shareCard)) {
                Label("Share as a card", systemImage: "photo")
            }
        }
        ShareLink(item: RecipeShare.text(for: recipe, score: score), subject: Text(recipe.name),
                  preview: SharePreview(recipe.name)) {
            Label("Share the recipe text", systemImage: "text.alignleft")
        }
    }

    @ViewBuilder
    private var sourceLinks: some View {
        if !recipe.sourceURL.isEmpty, let url = URL(string: recipe.sourceURL) {
            Link(destination: url) { Label("Open the original", systemImage: "arrow.up.right.square") }
        }
        if let credit = recipe.credit {
            Button("More from " + credit.display, systemImage: "person") { creator = CreatorRef(key: credit.key) }
        }
    }

    private func renderCard(_ score: Double?) {
        shareCard = ShareCard.render(RecipeShareCard(name: recipe.name, makes: recipe.makesLine,
                                                     ingredients: recipe.ingredients, macros: recipe.macroLine,
                                                     score: score, feeling: recipe.ratedFeeling))
    }

    /// Leaves the page first, then deletes: a page on its way out must not read a recipe that's gone.
    private func delete(from recipes: [Recipe]) {
        let target = recipe
        let store = context
        gone = true
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            Ranking.remove(target, among: recipes)
            store.delete(target)
        }
    }
}
#endif
