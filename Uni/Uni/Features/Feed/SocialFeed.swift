import Foundation

nonisolated struct SocialCook: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let handle: String
    let displayName: String

    private enum CodingKeys: String, CodingKey {
        case id, handle
        case displayName = "display_name"
    }
}

nonisolated struct SharedRecipeSummary: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let title: String
}

nonisolated struct SharedRecipe: Decodable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let ingredients: [String]
    let instructions: [String]
    let cook: SocialCook
    let tags: [String]?
    let origin: RecipeOrigin?
    let adaptedFrom: String?
    let sourceName: String?
    let sourceURL: String?

    private enum CodingKeys: String, CodingKey {
        case id, title, ingredients, instructions, cook, tags, origin
        case adaptedFrom = "adapted_from"
        case sourceName = "source_name"
        case sourceURL = "source_url"
    }

    var isImported: Bool {
        origin == .imported || (origin == .copy && sourceURL != nil)
    }

    var importItYourselfLink: String? {
        isImported ? originalLink?.absoluteString : nil
    }

    var originalLink: URL? {
        guard let sourceURL, let url = URL(string: sourceURL),
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    var creditLines: [String] {
        [adaptedFrom.map { "Adapted from \($0)" }, sourceName.map { "From \($0)" }].compactMap { $0 }
    }

    /// Prefill a new Kitchen draft, not an update to this public recipe.
    func makeKitchenDraft() -> RecipeWrite {
        RecipeWrite(
            title: title,
            sourceURL: nil,
            sourceName: nil,
            notes: nil,
            status: .draft,
            copiedFromRecipeID: id,
            tags: tags ?? [],
            ingredients: ingredients.map { IngredientWrite(id: UUID(), text: $0, quantity: nil, unit: nil) },
            instructions: instructions.map { InstructionWrite(id: UUID(), text: $0) }
        )
    }
}

nonisolated struct SocialMeal: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let caption: String?
    let photoPath: String
    let photoRatio: Double
    let cook: SocialCook
    var recipe: SharedRecipeSummary? = nil
    var disclosedTitle: String? = nil

    var displayTitle: String { recipe?.title ?? disclosedTitle ?? "Recipe unavailable" }

    private enum CodingKeys: String, CodingKey {
        case id, caption, cook
        case photoPath = "photo_path"
        case photoRatio = "photo_ratio"
    }

    func resolved(with label: SocialMealRecipeLabel?) -> SocialMeal {
        var meal = self
        guard let label else { return meal }
        switch label.state {
        case "readable":
            if let id = label.recipeID, let title = label.title {
                meal.recipe = SharedRecipeSummary(id: id, title: title)
            }
        case "title_only":
            meal.disclosedTitle = label.title
        default:
            break
        }
        return meal
    }

    static func resolve(_ meals: [SocialMeal], labels: [SocialMealRecipeLabel]) -> [SocialMeal] {
        let byMeal = Dictionary(labels.map { ($0.mealID, $0) }, uniquingKeysWith: { first, _ in first })
        return meals.map { $0.resolved(with: byMeal[$0.id]) }
    }
}

nonisolated struct SocialMealRecipeLabel: Decodable, Sendable {
    let mealID: UUID
    let state: String
    let recipeID: UUID?
    let title: String?

    private enum CodingKeys: String, CodingKey {
        case state, title
        case mealID = "meal_id"
        case recipeID = "recipe_id"
    }
}

/// Chronological posts remain in order. The shelf gives a first look at recipes
/// that weren't already shown above it, without claiming personalized ranking.
nonisolated struct SocialFeedSection: Sendable {
    let leadingMeals: [SocialMeal]
    let recommendations: [SocialMeal]
    let remainingMeals: [SocialMeal]

    init(meals: [SocialMeal]) {
        let shelfPosition = 8
        guard meals.count > shelfPosition else {
            leadingMeals = meals
            recommendations = []
            remainingMeals = []
            return
        }
        let leading = meals.prefix(shelfPosition)
        let remaining = meals.dropFirst(shelfPosition)
        var seen = Set(leading.compactMap { $0.recipe?.id })
        var candidates: [SocialMeal] = []
        for meal in remaining {
            guard let recipeID = meal.recipe?.id, seen.insert(recipeID).inserted else { continue }
            candidates.append(meal)
            if candidates.count == 6 { break }
        }
        let shelfCount = candidates.count >= 6 ? 6 : candidates.count >= 3 ? 3 : 0
        if shelfCount > 0 {
            leadingMeals = Array(leading)
            recommendations = Array(candidates.prefix(shelfCount))
            remainingMeals = Array(remaining)
        } else {
            leadingMeals = meals
            recommendations = []
            remainingMeals = []
        }
    }
}
