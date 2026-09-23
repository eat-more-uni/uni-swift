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
            itemWidth: 28,
            itemHeight: 26,
            iconSize: 14,
            inset: 5,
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

    private let columns = [
        GridItem(.flexible(), spacing: UniSpace.s3),
        GridItem(.flexible())
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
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
                        coverRefreshID: store.coverRefreshID(for: recipe.id)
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
            RecipeDetailView(store: store, recipe: recipe)
        } label: {
            RecipeTile(
                recipe: recipe,
                folders: foldersForRecipe(recipe),
                coverRefreshID: store.coverRefreshID(for: recipe.id)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct RecipeTile: View {
    let recipe: Recipe
    let folders: [Folder]
    let coverRefreshID: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RecipeCoverImage(path: recipe.coverPath, refreshID: coverRefreshID)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))

            Text(recipe.displayTitle)
                .font(.system(size: 16, weight: recipe.status == .draft ? .regular : .medium))
                .foregroundStyle(UniColor.ink1)
                .lineLimit(2, reservesSpace: true)
                .padding(.top, 9)

            Text(metadata)
                .uniText(UniFont.meta)
                .lineLimit(1)
                .padding(.top, UniSpace.s1)
        }
        .opacity(recipe.status == .draft ? 0.62 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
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
