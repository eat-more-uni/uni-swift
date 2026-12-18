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
}

nonisolated struct SocialMeal: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let caption: String?
    let photoPath: String
    let photoRatio: Double
    let cook: SocialCook
    let recipe: SharedRecipeSummary

    private enum CodingKeys: String, CodingKey {
        case id, caption, cook, recipe
        case photoPath = "photo_path"
        case photoRatio = "photo_ratio"
    }
}

/// Chronological posts remain in order. The small shelf uses one recent meal
/// per recipe, without pretending the first release has personalized ranking.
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
        var seen = Set<UUID>()
        var candidates: [SocialMeal] = []
        for meal in meals where seen.insert(meal.recipe.id).inserted {
            candidates.append(meal)
            if candidates.count == 6 { break }
        }
        let shelfCount = candidates.count >= 6 ? 6 : candidates.count >= 3 ? 3 : 0
        if shelfCount > 0 {
            leadingMeals = Array(meals.prefix(shelfPosition))
            recommendations = Array(candidates.prefix(shelfCount))
            remainingMeals = Array(meals.dropFirst(shelfPosition))
        } else {
            leadingMeals = meals
            recommendations = []
            remainingMeals = []
        }
    }
}
