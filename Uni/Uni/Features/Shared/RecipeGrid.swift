import SwiftUI

enum RecipeViewMode: CaseIterable, Identifiable {
    case gallery
    case list

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .gallery: "square.grid.2x2"
        case .list: "rectangle.grid.1x2"
        }
    }

    var title: String {
        switch self {
        case .gallery: "Gallery"
        case .list: "List"
        }
    }
}

struct RecipeViewToggle: View {
    @Binding var mode: RecipeViewMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(RecipeViewMode.allCases) { item in
                UniIconButton(
                    item.title,
                    systemImage: item.systemImage,
                    size: .compact,
                    isSelected: mode == item
                ) {
                    withAnimation(UniMotion.liquid) { mode = item }
                }
            }
        }
    }
}

struct RecipeGrid: View {
    let recipes: [Recipe]
    let store: RecipeStore
    let foldersForRecipe: (Recipe) -> [Folder]
    let allowsDragging: Bool
    /// While set, tapping a tile selects it instead of opening it.
    var selection: Binding<Set<Recipe.ID>>? = nil
    @Namespace private var transitionNamespace

    var body: some View {
        MasonryLayout() {
            ForEach(recipes) { recipe in
                if let selection {
                    selectableTile(for: recipe, selection: selection)
                } else {
                    tileLink(for: recipe)
                }
            }
        }
        .padding(.horizontal, GalleryLayoutMetrics.bezel)
    }

    private func selectableTile(for recipe: Recipe, selection: Binding<Set<Recipe.ID>>) -> some View {
        RecipeSelectionButton(recipeID: recipe.id, selection: selection) { isSelected in
            RecipeTile(
                recipe: recipe,
                folders: foldersForRecipe(recipe),
                coverRefreshID: store.coverRefreshID(for: recipe.id),
                preservesCoverRatio: true,
                isSelected: isSelected
            )
        }
    }

    @ViewBuilder
    private func tileLink(for recipe: Recipe) -> some View {
        if allowsDragging {
            link(for: recipe)
                .draggable(recipe.id.uuidString) {
                    RecipeTile(
                        recipe: recipe,
                        folders: foldersForRecipe(recipe),
                        coverRefreshID: store.coverRefreshID(for: recipe.id),
                        preservesCoverRatio: false
                    )
                    .frame(width: 180)
                    .padding(UniSpace.s2)
                    .background(UniColor.canvas)
                }
        } else {
            link(for: recipe)
        }
    }

    private func link(for recipe: Recipe) -> some View {
        NavigationLink {
            destination(for: recipe)
        } label: {
            RecipeTile(
                recipe: recipe,
                folders: foldersForRecipe(recipe),
                coverRefreshID: store.coverRefreshID(for: recipe.id),
                preservesCoverRatio: true,
                transitionNamespace: transitionNamespace
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func destination(for recipe: Recipe) -> some View {
        if #available(iOS 18.0, *) {
            RecipeDetailView(store: store, recipe: recipe, revealsAfterZoom: true)
                .navigationTransition(.zoom(sourceID: recipe.id, in: transitionNamespace))
        } else {
            RecipeDetailView(store: store, recipe: recipe)
        }
    }
}

private struct RecipeTile: View {
    @Environment(\.recipeGathering) private var gathering

    let recipe: Recipe
    let folders: [Folder]
    let coverRefreshID: UUID
    let preservesCoverRatio: Bool
    var transitionNamespace: Namespace.ID? = nil
    /// Non-nil while the tile is selectable.
    var isSelected: Bool? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cover

            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.displayTitle)
                    .font(.system(size: 13, weight: recipe.status == .draft ? .regular : .medium))
                    .foregroundStyle(UniColor.ink1)
                    .lineLimit(2)

                if let sourceHost = recipe.sourceHost {
                    Text(sourceHost)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(UniColor.gray)
                        .lineLimit(1)
                }
            }
            .padding(.top, UniSpace.s2)
            .padding(.horizontal, UniSpace.s1)
            .opacity(gathering?.hidesSurroundings == true ? 0 : 1)
        }
        .opacity(recipe.status == .draft ? 0.62 : 1)
        .opacity(gathering?.hidesSurroundings == true && gathering?.isFlying(recipe.id) == false ? 0 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var cover: some View {
        let image = RecipeCoverImage(
            path: recipe.coverPath,
            refreshID: coverRefreshID,
            contentMode: preservesCoverRatio ? .fit : .fill,
            placeholderTitle: recipe.displayTitle,
            placeholderAspectRatio: 1
        )
        .aspectRatio(preservesCoverRatio ? nil : 4 / 3, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
        .gatherLanding(recipe.id, in: gathering)
        .overlay {
            if isSelected == true {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .strokeBorder(UniColor.teal, lineWidth: 3)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let isSelected {
                RecipeSelectionMark(isSelected: isSelected)
                    .padding(UniSpace.s2)
                    .transition(.scale.combined(with: .opacity))
            }
        }

        if #available(iOS 18.0, *), let transitionNamespace {
            image.matchedTransitionSource(id: recipe.id, in: transitionNamespace)
        } else {
            image
        }
    }

}

/// Toggles a recipe in or out of a selection, with a selection tick.
struct RecipeSelectionButton<Label: View>: View {
    let recipeID: Recipe.ID
    @Binding var selection: Set<Recipe.ID>
    @ViewBuilder let label: (Bool) -> Label

    var body: some View {
        let isSelected = selection.contains(recipeID)
        Button {
            if isSelected {
                selection.remove(recipeID)
            } else {
                selection.insert(recipeID)
            }
        } label: {
            label(isSelected)
                .animation(UniMotion.standard, value: isSelected)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The check over a recipe cover while picking recipes.
struct RecipeSelectionMark: View {
    let isSelected: Bool
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? UniColor.teal : Color.black.opacity(0.25))
            Circle()
                .strokeBorder(.white, lineWidth: 1.5)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}
