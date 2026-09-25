import SwiftUI

struct RecipeRows: View {
    let recipes: [Recipe]
    let store: RecipeStore
    let foldersForRecipe: (Recipe) -> [Folder]
    let allowsDragging: Bool

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(recipes) { recipe in
                rowLink(for: recipe)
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
    let recipe: Recipe
    let folders: [Folder]
    let coverRefreshID: UUID

    var body: some View {
        HStack(spacing: 14) {
            RecipeCoverImage(path: recipe.coverPath, refreshID: coverRefreshID)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))

            VStack(alignment: .leading, spacing: UniSpace.s1) {
                Text(recipe.displayTitle)
                    .font(.system(size: 16, weight: recipe.status == .draft ? .regular : .medium))
                    .foregroundStyle(UniColor.ink1)
                    .lineLimit(1)

                Text(metadata)
                    .uniText(UniFont.meta)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .opacity(recipe.status == .draft ? 0.62 : 1)
        .padding(.vertical, UniSpace.s3)
        .padding(.horizontal, UniSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(UniColor.hairline)
                .frame(height: 1)
                .padding(.leading, UniSpace.s5 + 56 + 14)
                .padding(.trailing, UniSpace.s5)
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
