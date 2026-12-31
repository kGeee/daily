#if os(iOS)
import SwiftUI
import SwiftData

/// Every saved recipe, what you can make now first.
struct OneRecipesPage: View {
    @Environment(\.modelContext) private var context
    @State private var query = ""
    @State private var filter: OneFood.Filter?
    @State private var editing: Recipe?
    @State private var deleting: Recipe?
    /// Kept apart from `deleting`, so the question never reads a recipe that's gone.
    @State private var deletingName = ""
    @State private var askDelete = false

    private let columns = [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)]

    var body: some View {
        OneScope { data in page(data) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { OneAddRecipePage() } label: { OneFoodBarIcon(symbol: "plus") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add a recipe")
                }
            }
            .sheet(item: $editing) { recipe in AddRecipeSheet(recipe: recipe) }
    }

    private func page(_ data: OneData) -> some View {
        let picks = OneFood.picks(data.recipes, stock: data.stock, now: data.now)
        let shown = OneFood.search(query, filter: filter, in: picks)

        return OnePage("Recipes") {
            if picks.isEmpty {
                empty
            } else {
                OneFoodSearchField(prompt: picks.count == 1 ? "Search your recipe" : "Search \(picks.count) recipes", text: $query)
                chips(OneFood.filters(for: picks))
                if shown.isEmpty {
                    OneNote(nothing).padding(.top, 8)
                } else {
                    grid(shown)
                }
            }
        }
        .confirmationDialog("Delete \(deletingName)?", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete(from: data.recipes) }
        } message: {
            Text("Meals you already logged stay.")
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            OneNote("Nothing saved yet. Recipes you save show up here, and Daily tells you which ones you can make with what’s at home.")
            NavigationLink { OneAddRecipePage() } label: { Text("Add a recipe") }
                .buttonStyle(SpotButtonStyle(fill: Palette.food, ink: Palette.onAccent))
        }
        .padding(.top, 8)
    }

    private var nothing: String {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return "No recipes match “\(query)”." }
        if filter == .canMake { return "Nothing right now. Put what’s at home in your kitchen, and what you can make shows up here." }
        return "Nothing here yet."
    }

    private func chips(_ filters: [OneFood.Filter]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filters) { item in
                    OneChip(item.title, isOn: filter == item) {
                        withAnimation(.snappy) { filter = filter == item ? nil : item }
                    }
                }
            }
            .padding(.horizontal, 18)
        }
        .padding(.horizontal, -18)
    }

    private func grid(_ picks: [OneFood.Pick]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(picks) { pick in tile(pick) }
        }
        .padding(.top, 2)
    }

    private func tile(_ pick: OneFood.Pick) -> some View {
        NavigationLink { OneRecipePage(recipe: pick.recipe) } label: {
            OneFoodTile(recipe: pick.recipe, haveAll: pick.haveAll)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editing = pick.recipe }
            Button("Delete", systemImage: "trash", role: .destructive) {
                deleting = pick.recipe
                deletingName = pick.recipe.name
                askDelete = true
            }
        }
    }

    private func delete(from recipes: [Recipe]) {
        guard let recipe = deleting else { return }
        deleting = nil
        Ranking.remove(recipe, among: recipes)
        context.delete(recipe)
    }
}

/// A round button in the bar at the top, like the gear on Food.
struct OneFoodBarIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.daily(size: 17, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .frame(width: 40, height: 40)
            .background(Palette.card, in: Circle())
            .contentShape(Circle())
    }
}

/// A search box in a white pill.
struct OneFoodSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Palette.muted))
                .font(.daily(size: 17))
                .foregroundStyle(Palette.ink)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityLabel(prompt)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.daily(size: 17))
                        .foregroundStyle(Palette.faint)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, text.isEmpty ? 18 : 6)
        .frame(minHeight: 52)
        .background(Palette.card, in: Capsule())
    }
}
#endif
