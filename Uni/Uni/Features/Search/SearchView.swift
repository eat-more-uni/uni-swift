import SwiftUI

enum KitchenSearchScope: CaseIterable, Equatable {
    case recipes
    case folders

    var title: String {
        switch self {
        case .recipes: "Recipes"
        case .folders: "Folders"
        }
    }
}

nonisolated enum KitchenSearch {
    struct RecipeResult: Identifiable {
        let recipe: Recipe
        let reason: String

        var id: Recipe.ID { recipe.id }
    }

    struct FolderResult: Identifiable {
        let folder: Folder
        let recipeCount: Int
        let reason: String

        var id: Folder.ID { folder.id }
    }

    static func recipes(matching query: String, in recipes: [Recipe]) -> [RecipeResult] {
        let query = normalized(query)
        guard !query.isEmpty else { return [] }

        return recipes.compactMap { recipe in
            guard recipe.status == .published else { return nil }
            if contains(recipe.title, query) {
                return RecipeResult(recipe: recipe, reason: "Title match")
            }
            if let tag = recipe.tags.first(where: { contains($0, query) }) {
                return RecipeResult(recipe: recipe, reason: "Tag · \(tag)")
            }
            if let ingredient = recipe.ingredients.first(where: { contains($0.text, query) }) {
                return RecipeResult(recipe: recipe, reason: "Ingredient · \(ingredient.text)")
            }
            return nil
        }
    }

    static func folders(
        matching query: String,
        in folders: [Folder],
        recipes: [Recipe]
    ) -> [FolderResult] {
        let query = normalized(query)
        guard !query.isEmpty else { return [] }
        let recipeMatches = Set(self.recipes(matching: query, in: recipes).map(\.recipe.id))

        return folders.compactMap { folder in
            let members = recipes.filter {
                $0.status == .published && $0.folderIDs.contains(folder.id)
            }
            if contains(folder.name, query) {
                return FolderResult(
                    folder: folder,
                    recipeCount: members.count,
                    reason: "Name match"
                )
            }
            let matchCount = members.count { recipeMatches.contains($0.id) }
            guard matchCount > 0 else { return nil }
            return FolderResult(
                folder: folder,
                recipeCount: members.count,
                reason: "Contains \(matchCount) \(matchCount == 1 ? "match" : "matches")"
            )
        }
    }

    private static func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func contains(_ value: String, _ query: String) -> Bool {
        value.localizedCaseInsensitiveContains(query)
    }
}

struct KitchenSearchDropdown: View {
    let query: String
    @Binding var scope: KitchenSearchScope
    let recipes: [Recipe]
    let folders: [Folder]
    let suggestedTags: [String]
    let coverRefreshID: (UUID) -> UUID
    let selectTag: (String) -> Void
    let openRecipe: (Recipe) -> Void
    let openFolder: (Folder) -> Void

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            scopeFilters
            Rectangle()
                .fill(UniColor.hairline)
                .frame(height: 1)
            content
        }
        .padding(UniSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.lg)
                .strokeBorder(UniColor.hairlineStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
    }

    private var scopeFilters: some View {
        HStack(spacing: UniSpace.s2) {
            ForEach(KitchenSearchScope.allCases, id: \.title) { option in
                UniTagChip(title: option.title, isSelected: scope == option) {
                    withAnimation(UniMotion.standard) { scope = option }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            idle
        } else {
            switch scope {
            case .recipes:
                recipeResults
            case .folders:
                folderResults
            }
        }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Your tags")
                .uniText(UniFont.overline)
            if suggestedTags.isEmpty {
                Text("Search titles, ingredients, and tags in your kitchen.")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)
            } else {
                TagFlowLayout {
                    ForEach(suggestedTags, id: \.self) { tag in
                        UniTagChip(title: tag, isSelected: false) { selectTag(tag) }
                    }
                }
            }
        }
        .padding(.vertical, UniSpace.s1)
    }

    @ViewBuilder
    private var recipeResults: some View {
        let results = KitchenSearch.recipes(matching: trimmedQuery, in: recipes)
        if results.isEmpty {
            noMatches
        } else {
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                Text(count(results.count, singular: "recipe"))
                    .uniText(UniFont.meta)
                    .foregroundStyle(UniColor.ink3)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { result in
                            recipeRow(result)
                        }
                    }
                }
                .frame(maxHeight: 340)
            }
        }
    }

    @ViewBuilder
    private var folderResults: some View {
        let results = KitchenSearch.folders(
            matching: trimmedQuery,
            in: folders,
            recipes: recipes
        )
        if results.isEmpty {
            noMatches
        } else {
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                Text(count(results.count, singular: "folder"))
                    .uniText(UniFont.meta)
                    .foregroundStyle(UniColor.ink3)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { result in
                            folderRow(result)
                        }
                    }
                }
                .frame(maxHeight: 340)
            }
        }
    }

    private func recipeRow(_ result: KitchenSearch.RecipeResult) -> some View {
        Button { openRecipe(result.recipe) } label: {
            HStack(spacing: UniSpace.s3) {
                RecipeCoverImage(
                    path: result.recipe.coverPath,
                    refreshID: coverRefreshID(result.recipe.id)
                )
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))

                VStack(alignment: .leading, spacing: UniSpace.s1) {
                    Text(result.recipe.displayTitle)
                        .uniText(UniFont.rowTitle)
                        .foregroundStyle(UniColor.ink1)
                        .lineLimit(1)
                    Text(result.reason)
                        .uniText(UniFont.meta)
                        .foregroundStyle(UniColor.terracottaInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, UniSpace.s2)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(UniColor.hairline).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func folderRow(_ result: KitchenSearch.FolderResult) -> some View {
        Button { openFolder(result.folder) } label: {
            HStack(spacing: UniSpace.s3) {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .fill(UniColor.surfaceWarm2)
                    .frame(width: 48, height: 48)
                    .overlay {
                        Image(systemName: "folder")
                            .font(.system(size: 19))
                            .foregroundStyle(UniColor.ink3)
                    }
                VStack(alignment: .leading, spacing: UniSpace.s1) {
                    Text(result.folder.name)
                        .uniText(UniFont.rowTitle)
                        .foregroundStyle(UniColor.ink1)
                        .lineLimit(1)
                    Text("\(count(result.recipeCount, singular: "recipe")) · \(result.reason)")
                        .uniText(UniFont.meta)
                        .foregroundStyle(UniColor.ink3)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(UniColor.hairlineStrong)
            }
            .padding(.vertical, UniSpace.s2)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(UniColor.hairline).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var noMatches: some View {
        VStack(spacing: UniSpace.s2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(UniColor.gray)
            Text("No matches for \(trimmedQuery)")
                .uniText(UniFont.title2)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, UniSpace.s5)
        .frame(maxWidth: .infinity)
    }

    private func count(_ value: Int, singular: String) -> String {
        "\(value) \(value == 1 ? singular : singular + "s")"
    }
}
