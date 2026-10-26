import SwiftUI

/// Draws a `RecipeMap` as a grid: prep rows across the top, ingredients down the left,
/// and each step a box spanning the rows it combines. Scrolls sideways when it's wider than the screen.
struct RecipeMapView: View {
    let map: RecipeMap
    var ingredientWidth: CGFloat = 132
    var stepWidth: CGFloat = 76

    var body: some View {
        if let root = map.tree {
            let width = ingredientWidth + CGFloat(root.column) * stepWidth
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(Array(map.prep.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.daily(.footnote).weight(.semibold))
                            .foregroundStyle(Palette.foodText)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                            .frame(width: width)
                            .background(Palette.foodTint)
                            .overlay(Rectangle().stroke(Palette.food, lineWidth: 0.75))
                    }
                    RecipeMapNodeView(node: root, padTo: root.column,
                                      ingredientWidth: ingredientWidth, stepWidth: stepWidth)
                }
                .overlay(Rectangle().stroke(Palette.food, lineWidth: 2))
                .padding(1)
            }
        }
    }
}

/// One box and everything feeding into it. `padTo` is the column the parent box sits just after,
/// so blanks fill any columns this branch skips.
private struct RecipeMapNodeView: View {
    let node: RecipeMap.Node
    let padTo: Int
    let ingredientWidth: CGFloat
    let stepWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            if node.isIngredient {
                Text(node.text)
                    .font(.daily(.footnote))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .frame(width: ingredientWidth, alignment: .leading)
                    .frame(minHeight: 40)
                    .frame(maxHeight: .infinity)
                    .background(Palette.card)
                    .overlay(Rectangle().stroke(Palette.food, lineWidth: 0.75))
            } else {
                VStack(spacing: 0) {
                    ForEach(node.children) { child in
                        RecipeMapNodeView(node: child, padTo: node.column - 1,
                                          ingredientWidth: ingredientWidth, stepWidth: stepWidth)
                    }
                }
                Text(node.text)
                    .font(.daily(.footnote).weight(.semibold))
                    .foregroundStyle(Palette.foodText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(6)
                    .frame(width: stepWidth)
                    .frame(maxHeight: .infinity)
                    .background(Palette.foodTint)
                    .overlay(Rectangle().stroke(Palette.food, lineWidth: 0.75))
            }
            ForEach(0..<RecipeMap.Node.blanks(between: node, and: padTo + 1), id: \.self) { _ in
                Rectangle()
                    .fill(Palette.card)
                    .frame(width: stepWidth)
                    .frame(maxHeight: .infinity)
                    .overlay(Rectangle().stroke(Palette.food, lineWidth: 0.75))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The recipe-map card on a recipe page: the map, or a button to make one.
struct RecipeMapCard: View {
    @Bindable var recipe: Recipe
    @State private var working = false
    @State private var errorText: String?
    @State private var fullScreen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Recipe map")
                Spacer()
                if recipe.map != nil {
                    Menu {
                        Button("View full screen", systemImage: "arrow.up.left.and.arrow.down.right") { fullScreen = true }
                        Button("Remake from the steps", systemImage: "arrow.clockwise") { Task { await make() } }
                        Button("Remove map", systemImage: "trash", role: .destructive) { recipe.mapJSON = "" }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.daily(size: 14, weight: .bold))
                            .foregroundStyle(Palette.muted)
                            .frame(width: 30, height: 30)
                    }
                    .disabled(working)
                }
            }
            if working {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Mapping the steps…")
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            } else if let map = recipe.map {
                RecipeMapView(map: map)
                    .onTapGesture { fullScreen = true }
            } else {
                Text("See the whole recipe at a glance: ingredients on the left, each step spanning what it combines.")
                    .font(.daily(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await make() }
                } label: {
                    Label("Make a recipe map", systemImage: "square.grid.3x3.square")
                        .font(.daily(.subheadline).weight(.bold))
                        .foregroundStyle(Palette.foodText)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(Palette.foodTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canMake)
                .opacity(canMake ? 1 : 0.5)
                if !Keychain.hasKey {
                    Text("Needs an Anthropic key (Settings → AI).")
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.faint)
                } else if recipe.steps.isEmpty || recipe.ingredients.isEmpty {
                    Text("Add ingredients and steps first.")
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.faint)
                }
            }
            if let errorText {
                Text(errorText)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.danger)
            }
        }
        .card()
        .fullScreenSheet(isPresented: $fullScreen) {
            RecipeMapFullScreen(name: recipe.name, map: recipe.map)
        }
    }

    private var canMake: Bool {
        Keychain.hasKey && !recipe.steps.isEmpty && !recipe.ingredients.isEmpty
    }

    private func make() async {
        working = true
        errorText = nil
        defer { working = false }
        do {
            let map = try await RecipeMapAI.build(name: recipe.name, ingredients: recipe.ingredients, steps: recipe.steps)
            guard map.tree != nil else {
                errorText = "Couldn't map these steps. Try again."
                return
            }
            recipe.mapJSON = map.json
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// The map on its own, with room to read it (scrolls both ways). Handy on the counter while cooking.
struct RecipeMapFullScreen: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let map: RecipeMap?

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                if let map {
                    RecipeMapView(map: map, ingredientWidth: 150, stepWidth: 90)
                        .padding(16)
                }
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(name)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
