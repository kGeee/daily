import SwiftUI
import SwiftData

/// Wraps a creator key so it can drive `.sheet(item:)`.
struct CreatorRef: Identifiable, Hashable {
    let key: String
    var id: String { key }
}

/// Initials in a circle, with a small badge for where they post.
struct CreatorAvatar: View {
    let credit: RecipeCredit
    var size: CGFloat = 44

    var body: some View {
        Text(credit.initials)
            .font(.daily(size: size * 0.36, weight: .heavy))
            .foregroundStyle(Palette.onAccent)
            .frame(width: size, height: size)
            .background(Palette.heroFood, in: Circle())
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: credit.platform.symbol)
                    .font(.daily(size: size * 0.22, weight: .bold))
                    .foregroundStyle(Palette.foodText)
                    .frame(width: size * 0.42, height: size * 0.42)
                    .background(Palette.card, in: Circle())
                    .offset(x: size * 0.06, y: size * 0.06)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Credit on a recipe

/// "Recipe by @handle": who made it, a link to the post and their page in Daily.
struct RecipeCreditCard: View {
    @Bindable var recipe: Recipe
    let moreCount: Int
    var onOpenCreator: () -> Void
    @State private var editing = false

    var body: some View {
        Group {
            if let credit = recipe.credit {
                VStack(alignment: .leading, spacing: 12) {
                    Button(action: onOpenCreator) {
                        HStack(spacing: 12) {
                            CreatorAvatar(credit: credit)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("RECIPE BY")
                                    .font(.daily(.caption2).weight(.heavy))
                                    .foregroundStyle(Palette.foodText)
                                Text(credit.name.isEmpty ? credit.display : credit.name)
                                    .font(.daily(.headline))
                                    .foregroundStyle(Palette.ink)
                                Text(subtitle(credit))
                                    .font(.daily(.caption))
                                    .foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.daily(.caption).weight(.bold))
                                .foregroundStyle(Palette.faint)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Recipe by \(credit.display). \(moreCount) more saved. Open their page")

                    HStack(spacing: 8) {
                        if let url = URL(string: recipe.sourceURL), !recipe.sourceURL.isEmpty {
                            Link(destination: url) { pill("Original post", symbol: "arrow.up.right.square") }
                        }
                        if let profile = credit.profileURL {
                            Link(destination: profile) { pill(credit.platform == .web ? "Website" : "Follow", symbol: "person.crop.circle.badge.plus") }
                        }
                        Spacer(minLength: 0)
                        Button("Edit") { editing = true }
                            .font(.daily(.caption).weight(.bold))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .card(fill: Palette.foodTint)
            } else {
                Button { editing = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.daily(size: 18, weight: .semibold))
                            .foregroundStyle(Palette.food)
                            .frame(width: 44, height: 44)
                            .background(Palette.circle, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Who made this?")
                                .font(.daily(.subheadline).weight(.bold))
                                .foregroundStyle(Palette.ink)
                            Text("Credit the creator and keep their recipes together")
                                .font(.daily(.caption))
                                .foregroundStyle(Palette.muted)
                        }
                        Spacer()
                    }
                    .card()
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $editing) { CreditEditorSheet(recipe: recipe) }
    }

    private func subtitle(_ credit: RecipeCredit) -> String {
        var parts: [String] = []
        if !credit.name.isEmpty && !credit.handle.isEmpty { parts.append(credit.display) }
        parts.append(credit.platform.title)
        parts.append(moreCount == 0 ? "your only recipe from them" : "\(moreCount) more saved")
        return parts.joined(separator: " · ")
    }

    private func pill(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.daily(.caption).weight(.bold))
            .foregroundStyle(Palette.foodText)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Palette.card, in: Capsule())
    }
}

/// Set or fix who made a recipe.
struct CreditEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var recipe: Recipe
    @State private var name = ""
    @State private var handle = ""
    @State private var platform: CreatorPlatform = .instagram

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Where", selection: $platform) {
                        ForEach(CreatorPlatform.allCases) { p in Label(p.title, systemImage: p.symbol).tag(p) }
                    }
                    TextField(platform == .web ? "Website (e.g. seriouseats.com)" : "@handle", text: $handle)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                    TextField("Name (optional)", text: $name)
                } footer: {
                    Text("Recipes with the same creator are kept together on their page under Food → Recipes.")
                }
                if recipe.credit != nil {
                    Section {
                        Button("Remove credit", role: .destructive) {
                            recipe.credit = nil
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Who made it")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let credit = RecipeCredit(name: name.trimmingCharacters(in: .whitespaces),
                                                  handle: RecipeCredits.cleanHandle(handle), platform: platform)
                        recipe.credit = credit.isEmpty ? nil : credit
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let c = recipe.credit {
                    name = c.name
                    handle = c.handle
                    platform = c.platform
                } else if let url = URL(string: recipe.sourceURL), !recipe.sourceURL.isEmpty {
                    platform = CreatorPlatform.from(url: url)
                    handle = RecipeCredits.handle(in: url) ?? ""
                }
            }
        }
    }
}

// MARK: - A creator's page

struct CreatorPageView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Recipe.createdAt, order: .reverse) private var recipes: [Recipe]
    let key: String
    @State private var viewing: Recipe?

    var body: some View {
        let group = Creators.groups(recipes).first { $0.credit.key == key }
        let scores = Ranking.scores(recipes)
        NavigationStack {
            ScrollView {
                if let group {
                    content(group, scores: scores)
                } else {
                    Text("No recipes from this creator anymore.")
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                        .padding(40)
                }
            }
            .background(Palette.bg.ignoresSafeArea())
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $viewing) { RecipeDetailView(recipe: $0) }
        }
    }

    private func content(_ group: CreatorGroup, scores: [ObjectIdentifier: Double]) -> some View {
        let credit = group.credit
        let loved = group.recipes.filter { $0.ratedFeeling == .loved }.count
        let rated = group.recipes.compactMap { scores[ObjectIdentifier($0)] }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 8) {
                CreatorAvatar(credit: credit, size: 84)
                Text(credit.name.isEmpty ? credit.display : credit.name)
                    .font(.daily(size: 26, weight: .heavy))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                Text((credit.name.isEmpty ? "" : credit.display + " · ") + credit.platform.title)
                    .font(.daily(.subheadline))
                    .foregroundStyle(Palette.muted)
                if let profile = credit.profileURL {
                    Link(destination: profile) {
                        Label(credit.platform == .web ? "Visit website" : "Open on \(credit.platform.title)",
                              systemImage: "arrow.up.right.square")
                            .font(.daily(.subheadline).weight(.bold))
                            .foregroundStyle(Palette.onAccent)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(Palette.food, in: Capsule())
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)

            HStack(spacing: 10) {
                stat("\(group.recipes.count)", group.recipes.count == 1 ? "recipe saved" : "recipes saved")
                stat("\(loved)", "loved")
                stat(rated.isEmpty ? "—" : String(format: "%.1f", rated.reduce(0, +) / Double(rated.count)), "avg score")
            }

            VStack(spacing: 0) {
                ForEach(group.recipes) { recipe in
                    HStack(spacing: 4) {
                        Button { viewing = recipe } label: {
                            HStack(spacing: 12) {
                                if recipe.ratedFeeling == nil {
                                    Image(systemName: "fork.knife")
                                        .foregroundStyle(Palette.faint)
                                        .frame(width: 44, height: 44)
                                        .background(Palette.circle, in: Circle())
                                } else {
                                    ScoreBadge(score: scores[ObjectIdentifier(recipe)], feeling: recipe.ratedFeeling)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(recipe.name)
                                        .font(.daily(.subheadline).weight(.bold))
                                        .foregroundStyle(Palette.ink)
                                        .lineLimit(1)
                                    Text("Saved " + recipe.createdAt.formatted(.dateTime.month(.abbreviated).day().year())
                                         + (recipe.macroLine.map { " · " + $0 } ?? ""))
                                        .font(.daily(.caption))
                                        .foregroundStyle(Palette.muted)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if let url = URL(string: recipe.sourceURL), !recipe.sourceURL.isEmpty {
                            Link(destination: url) {
                                Image(systemName: "arrow.up.right.square")
                                    .foregroundStyle(Palette.foodText)
                                    .frame(width: 40, height: 40)
                            }
                            .accessibilityLabel("Open the original post for \(recipe.name)")
                        }
                    }
                    if recipe.persistentModelID != group.recipes.last?.persistentModelID {
                        Divider().overlay(Palette.line)
                    }
                }
            }
            .card(padding: 12)

            ShareLink(item: thanks(group)) {
                Label("Send them a thank-you", systemImage: "heart.text.square")
                    .font(.daily(.subheadline).weight(.bold))
                    .foregroundStyle(Palette.foodText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(16)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.daily(size: 22, weight: .heavy))
                .foregroundStyle(Palette.ink)
            Text(label).font(.daily(.caption)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func thanks(_ group: CreatorGroup) -> String {
        Creators.thanks(credit: group.credit, recipeNames: group.recipes.map(\.name))
    }
}

// MARK: - On the recipes list

/// A row of the creators you've saved recipes from.
struct CreatorsStrip: View {
    let groups: [CreatorGroup]
    var onOpen: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Creators")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(groups) { group in
                        Button { onOpen(group.credit.key) } label: {
                            VStack(spacing: 5) {
                                CreatorAvatar(credit: group.credit, size: 56)
                                Text(group.credit.display)
                                    .font(.daily(.caption).weight(.bold))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                Text("\(group.recipes.count) recipe\(group.recipes.count == 1 ? "" : "s")")
                                    .font(.daily(.caption2))
                                    .foregroundStyle(Palette.muted)
                            }
                            .frame(width: 80)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(group.credit.display), \(group.recipes.count) recipes")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}
