import SwiftUI
import SwiftData

/// All your recipes: search, filter by how you rated them, best first.
struct RecipesSection: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", loved = "Loved", fine = "Fine", disliked = "Not again", unrated = "Unrated"
        var id: String { rawValue }

        func includes(_ recipe: Recipe) -> Bool {
            switch self {
            case .all: return true
            case .loved: return recipe.ratedFeeling == .loved
            case .fine: return recipe.ratedFeeling == .fine
            case .disliked: return recipe.ratedFeeling == .disliked
            case .unrated: return recipe.ratedFeeling == nil
            }
        }
    }

    @Query(sort: \Recipe.createdAt, order: .reverse) private var recipes: [Recipe]
    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var viewing: Recipe?
    @State private var rating: Recipe?
    @State private var adding = false
    @State private var importing = false
    @State private var creator: CreatorRef?

    /// Rated best first, then unrated newest first.
    private var shown: [Recipe] {
        let ranked = Ranking.list(recipes)
        let unrated = recipes.filter { $0.ratedFeeling == nil }
        return (ranked + unrated).filter {
            filter.includes($0) && RecipeSearch.matches(query, fields: RecipeSearch.fields(of: $0))
        }
    }

    var body: some View {
        let scores = Ranking.scores(recipes)
        let list = shown
        VStack(alignment: .leading, spacing: 12) {
            searchField
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Filter.allCases) { f in
                        ChoiceChip(title: f.rawValue, isOn: filter == f, tint: Palette.food) { filter = f }
                    }
                }
            }
            let creators = Creators.groups(recipes)
            if !creators.isEmpty && query.isEmpty {
                CreatorsStrip(groups: creators) { creator = CreatorRef(key: $0) }
            }
            if recipes.isEmpty {
                emptyState
            } else if list.isEmpty {
                Text(query.isEmpty ? "Nothing here yet." : "No recipes match \u{201C}\(query)\u{201D}.")
                    .font(.daily(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
            } else {
                VStack(spacing: 0) {
                    ForEach(list) { recipe in
                        row(recipe, score: scores[ObjectIdentifier(recipe)])
                        if recipe.persistentModelID != list.last?.persistentModelID {
                            Rectangle().fill(Palette.line).frame(height: 1).padding(.leading, 62)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            HStack(spacing: 10) {
                actionButton("New recipe", symbol: "plus") { adding = true }
                if AIOffer.isShown {
                    actionButton("Import", symbol: "square.and.arrow.down") { importing = true }
                }
            }
        }
        .sheet(item: $viewing) { recipe in
            RecipeDetailView(recipe: recipe)
        }
        .sheet(item: $rating) { recipe in
            RankRecipeSheet(recipe: recipe)
        }
        .sheet(item: $creator) { ref in
            CreatorPageView(key: ref.key)
        }
        .sheet(isPresented: $adding) {
            AddRecipeSheet(recipe: nil)
        }
        .sheet(isPresented: $importing) {
            ImportRecipeView()
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.faint)
            TextField("Search recipes or ingredients", text: $query)
                .noAutocapitalization()
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.faint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ recipe: Recipe, score: Double?) -> some View {
        HStack(spacing: 12) {
            Button {
                rating = recipe
            } label: {
                if recipe.ratedFeeling == nil {
                    Image(systemName: "star")
                        .font(.daily(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.faint)
                        .frame(width: 44, height: 44)
                        .background(Palette.circle, in: Circle())
                } else {
                    ScoreBadge(score: score, feeling: recipe.ratedFeeling)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(recipe.ratedFeeling == nil ? "Rate \(recipe.name)" : "Rerate \(recipe.name)")

            Button {
                viewing = recipe
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recipe.name)
                            .font(.daily(.subheadline).weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Text([recipe.cardLine, recipe.macroLine].compactMap { $0 }.joined(separator: " · "))
                            .font(.daily(.caption))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.daily(.caption).weight(.bold))
                        .foregroundStyle(Palette.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "book.closed")
                .font(.daily(size: 30, weight: .semibold))
                .foregroundStyle(Palette.food)
            Text("No recipes yet")
                .font(.daily(.headline))
                .foregroundStyle(Palette.ink)
            Text("Add one, or import from an Instagram reel, a screenshot or a friend's shared recipe.")
                .font(.daily(.subheadline))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func actionButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.daily(.subheadline).weight(.bold))
                .foregroundStyle(Palette.foodText)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// "How was it?" then "Which did you like more?" for a recipe, like rating a restaurant.
struct RankRecipeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var recipes: [Recipe]

    let recipe: Recipe

    @State private var feeling: RestaurantFeeling?
    @State private var group: [Recipe] = []
    @State private var insertion = RestaurantRanking.Insertion(count: 0)
    @State private var finished = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.daily(size: 15, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 36, height: 36)
                        .background(Palette.card, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(16)

            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.name)
                        .font(.daily(size: 28, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                    Text(recipe.cardLine)
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                }
                if finished {
                    doneView
                } else if feeling == nil {
                    feelingView
                } else {
                    compareView
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .animation(.snappy(duration: 0.3), value: feeling)
            .animation(.snappy(duration: 0.3), value: insertion)
            .animation(.snappy(duration: 0.3), value: finished)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: insertion)
        .sensoryFeedback(.success, trigger: finished)
    }

    private var feelingView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How was it?")
                .font(.daily(.title3).weight(.bold))
                .foregroundStyle(Palette.ink)
            ForEach(RestaurantFeeling.allCases) { f in
                Button {
                    choose(f)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: f.symbol)
                            .font(.daily(size: 18, weight: .semibold))
                            .foregroundStyle(f.color)
                            .frame(width: 44, height: 44)
                            .background(Palette.circle, in: Circle())
                        Text(f.title)
                            .font(.daily(.headline))
                            .foregroundStyle(Palette.ink)
                        Spacer()
                    }
                    .padding(12)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            if recipe.ratedFeeling != nil {
                Button("Clear my rating") {
                    Ranking.remove(recipe, among: recipes)
                    dismiss()
                }
                .font(.daily(.subheadline).weight(.semibold))
                .foregroundStyle(Palette.muted)
            }
        }
    }

    @ViewBuilder
    private var compareView: some View {
        if !insertion.isDone, insertion.middle < group.count {
            let other = group[insertion.middle]
            VStack(alignment: .leading, spacing: 12) {
                Text("Which did you like more?")
                    .font(.daily(.title3).weight(.bold))
                    .foregroundStyle(Palette.ink)
                compareCard(recipe, highlight: true) { answer(newIsBetter: true) }
                Text("or")
                    .font(.daily(.caption).weight(.bold))
                    .foregroundStyle(Palette.faint)
                    .frame(maxWidth: .infinity)
                compareCard(other, highlight: false) { answer(newIsBetter: false) }
                HStack {
                    Button("Too close to call") {
                        insertion.tie()
                        if insertion.isDone { finish() }
                    }
                    Spacer()
                    Button("Change rating") { feeling = nil }
                }
                .font(.daily(.subheadline).weight(.semibold))
                .foregroundStyle(Palette.muted)
                .padding(.top, 4)
            }
            .id(insertion.middle)
            .transition(.opacity.combined(with: .move(edge: .trailing)))
        }
    }

    private func compareCard(_ r: Recipe, highlight: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(r.rankTitle)
                    .font(.daily(.title3).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Text(r.rankSubtitle)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(highlight ? (feeling?.color ?? Palette.food) : Palette.line, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private var doneView: some View {
        let score = Ranking.scores(recipes)[ObjectIdentifier(recipe)]
        let list = Ranking.list(recipes)
        let place = (list.firstIndex { $0 === recipe } ?? 0) + 1
        return VStack(spacing: 16) {
            ScoreBadge(score: score, feeling: feeling, size: 120)
                .padding(.top, 20)
            Text("#\(place) of \(list.count) recipes")
                .font(.daily(.title3).weight(.heavy))
                .foregroundStyle(Palette.ink)
            DetailPrimaryButton(title: "Done", fill: Palette.food) { dismiss() }
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity)
    }

    private func choose(_ f: RestaurantFeeling) {
        feeling = f
        group = Ranking.ordered(recipes.filter { $0 !== recipe }, feeling: f)
        insertion = RestaurantRanking.Insertion(count: group.count)
        if insertion.isDone { finish() }
    }

    private func answer(newIsBetter: Bool) {
        insertion.answer(newIsBetter: newIsBetter)
        if insertion.isDone { finish() }
    }

    private func finish() {
        guard let feeling else { return }
        Ranking.insert(recipe, feeling: feeling, at: insertion.position, among: recipes)
        finished = true
    }
}
