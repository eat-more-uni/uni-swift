import SwiftUI

struct RecipeRows: View {
    let recipes: [Recipe]
    let store: RecipeStore
    let foldersForRecipe: (Recipe) -> [Folder]
    let allowsDragging: Bool
    /// While set, tapping a row selects it instead of opening it.
    var selection: Binding<Set<Recipe.ID>>? = nil

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(recipes) { recipe in
                if let selection {
                    RecipeSelectionButton(recipeID: recipe.id, selection: selection) { isSelected in
                        RecipeRow(
                            recipe: recipe,
                            folders: foldersForRecipe(recipe),
                            coverRefreshID: store.coverRefreshID(for: recipe.id),
                            isSelected: isSelected
                        )
                    }
                } else {
                    rowLink(for: recipe)
                }
            }
        }
    }

    @ViewBuilder
    private func rowLink(for recipe: Recipe) -> some View {
        if allowsDragging {
            link(for: recipe)
                .draggable(recipe.id.uuidString) {
                    RecipeRow(
                        recipe: recipe,
                        folders: foldersForRecipe(recipe),
                        coverRefreshID: store.coverRefreshID(for: recipe.id)
                    )
                    .frame(width: 280)
                    .background(UniColor.canvas)
                }
        } else {
            link(for: recipe)
        }
    }

    private func link(for recipe: Recipe) -> some View {
        NavigationLink {
            RecipeDetailView(store: store, recipe: recipe)
        } label: {
            RecipeRow(
                recipe: recipe,
                folders: foldersForRecipe(recipe),
                coverRefreshID: store.coverRefreshID(for: recipe.id)
            )
        }
        .buttonStyle(.plain)
    }
}

struct RecipeRow: View {
    @Environment(\.recipeGathering) private var gathering

    let recipe: Recipe
    let folders: [Folder]
    let coverRefreshID: UUID
    /// Non-nil while the row is selectable.
    var isSelected: Bool? = nil

    var body: some View {
        HStack(spacing: 14) {
            RecipeCoverImage(path: recipe.coverPath, refreshID: coverRefreshID)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
                .gatherLanding(recipe.id, in: gathering)
                .overlay {
                    if isSelected == true {
                        RoundedRectangle(cornerRadius: UniRadius.md)
                            .strokeBorder(UniColor.teal, lineWidth: 2)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let isSelected {
                        RecipeSelectionMark(isSelected: isSelected, size: 20)
                            .offset(x: 4, y: 4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }

            VStack(alignment: .leading, spacing: UniSpace.s1) {
                Text(recipe.displayTitle)
                    .font(.system(size: 15, weight: recipe.status == .draft ? .regular : .medium))
                    .foregroundStyle(UniColor.ink1)
                    .lineLimit(1)

                if let sourceHost = recipe.sourceHost {
                    Text(sourceHost)
                        .uniText(UniFont.meta)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(gathering?.hidesSurroundings == true ? 0 : 1)
        }
        .opacity(recipe.status == .draft ? 0.62 : 1)
        .opacity(gathering?.hidesSurroundings == true && gathering?.isFlying(recipe.id) == false ? 0 : 1)
        .padding(.vertical, UniSpace.s4)
        .padding(.horizontal, UniSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(UniColor.hairline)
                .frame(height: 1)
                .padding(.leading, UniSpace.s5 + 56 + 14)
                .padding(.trailing, UniSpace.s5)
                .opacity(gathering?.hidesSurroundings == true ? 0 : 1)
        }
    }

}
