import SwiftUI

enum RecipeViewMode: CaseIterable, Identifiable {
    case gallery
    case list

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .gallery: "square.grid.2x2"
        case .list: "list.bullet"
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
        UniFloatingPicker(
            selection: $mode,
            items: RecipeViewMode.allCases,
            appearance: .compact,
            systemImage: { $0.systemImage },
            title: { $0.title }
        )
    }
}

struct RecipeGrid: View {
    let recipes: [Recipe]
    let store: RecipeStore
    let foldersForRecipe: (Recipe) -> [Folder]
    let allowsDragging: Bool
    @Namespace private var transitionNamespace

    var body: some View {
        MasonryLayout() {
            ForEach(recipes) { recipe in
                tileLink(for: recipe)
            }
        }
        .padding(.horizontal, UniSpace.s5)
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
            RecipeDetailView(store: store, recipe: recipe)
                .navigationTransition(.zoom(sourceID: recipe.id, in: transitionNamespace))
        } else {
            RecipeDetailView(store: store, recipe: recipe)
        }
    }
}

private struct RecipeTile: View {
    let recipe: Recipe
    let folders: [Folder]
    let coverRefreshID: UUID
    let preservesCoverRatio: Bool
    var transitionNamespace: Namespace.ID? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cover

            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.displayTitle)
                    .font(.system(size: 14, weight: recipe.status == .draft ? .regular : .medium))
                    .foregroundStyle(UniColor.ink1)
                    .lineLimit(2)

                Text(metadata)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(UniColor.gray)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
        .opacity(recipe.status == .draft ? 0.62 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UniColor.surfaceWarm)
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.md)
                .stroke(UniColor.hairline, lineWidth: 1)
        }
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

        if #available(iOS 18.0, *), let transitionNamespace {
            image.matchedTransitionSource(id: recipe.id, in: transitionNamespace)
        } else {
            image
        }
    }

    private var metadata: String {
        if recipe.status == .draft {
            return "Draft"
        }

        if let sourceURL = recipe.sourceURL,
           let host = URL(string: sourceURL)?.host {
            return host.replacingOccurrences(of: "www.", with: "")
        }

        return folders.first?.name ?? "Unfiled"
    }
}
