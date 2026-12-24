import Foundation
import Supabase
import SwiftUI

extension EnvironmentValues {
    @Entry var eligibleSocialAccountID: UUID? = nil
    @Entry var socialMealLoader: @MainActor (UUID?) async throws -> [SocialMeal] = { try await SocialFeedClient.meals(profileID: $0) }
    @Entry var socialPhotoLoader: @MainActor (String) async throws -> Data = { try await SocialFeedClient.photo(path: $0) }
    @Entry var socialCookRecipesLoader: (@MainActor (UUID) async throws -> [SharedRecipeSummary])? = nil
    @Entry var sharedRecipeServices = SharedRecipeServices.live
}

struct SharedRecipeServices {
    var recipe: @MainActor (UUID) async throws -> SharedRecipe
    var ownProfile: @MainActor () async throws -> SocialCook?
    var isBookmarked: @MainActor (UUID) async throws -> Bool
    var setBookmark: @MainActor (UUID, Bool) async throws -> Void

    static let live = SharedRecipeServices(
        recipe: { try await SocialFeedClient.recipe(id: $0) },
        ownProfile: { try await SocialFeedClient.ownProfile() },
        isBookmarked: { try await SocialFeedClient.isBookmarked($0) },
        setBookmark: { try await SocialFeedClient.setBookmark($0, saved: $1) }
    )
}

/// Reads the social publication, never a private RecipeStore row. Direct
/// client writes are limited to bookmarks; meal publishing uses APIClient.
enum SocialFeedClient {
    private static let cookColumns = "id,handle,display_name"
    private static let mealColumns = "id,caption,photo_path,photo_ratio,"
        + "cook:social_profiles(\(cookColumns))"

    static func isEligible(account: UUID) async throws -> Bool {
        guard try await supabase.auth.session.user.id == account else { return false }
        let access: SocialAccessDecision = try await supabase.rpc("social_access").execute().value
        guard try await supabase.auth.session.user.id == account else { return false }
        return access.grantsAccess
    }

    static func meals(profileID: UUID? = nil) async throws -> [SocialMeal] {
        let query = supabase.from("social_meals").select(mealColumns)
        let scoped = profileID.map { query.eq("profile_id", value: $0.uuidString) } ?? query
        let meals: [SocialMeal] = try await scoped
            .order("posted_at", ascending: false)
            .order("id", ascending: false)
            .limit(24)
            .execute().value
        guard !meals.isEmpty else { return [] }
        let labels: [MealRecipeLabel] = try await supabase.from("social_meal_recipes")
            .select("meal_id,state,recipe_id,title")
            .in("meal_id", values: meals.map(\.id.uuidString))
            .execute().value
        let byMeal = Dictionary(labels.map { ($0.mealID, $0) }, uniquingKeysWith: { first, _ in first })
        return meals.map { meal in
            var resolved = meal
            guard let label = byMeal[meal.id] else { return resolved }
            switch label.state {
            case "readable":
                if let id = label.recipeID, let title = label.title {
                    resolved.recipe = SharedRecipeSummary(id: id, title: title)
                }
            case "title_only":
                resolved.disclosedTitle = label.title
            default:
                break
            }
            return resolved
        }
    }

    private nonisolated struct MealRecipeLabel: Decodable, Sendable {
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

    static func recipe(id: UUID) async throws -> SharedRecipe {
        try await supabase.from("social_recipes")
            .select("id,title,ingredients,instructions,tags,origin,adapted_from,source_name,source_url,"
                + "cook:social_profiles!social_recipes_profile_id_fkey(\(cookColumns))")
            .eq("id", value: id.uuidString)
            .single().execute().value
    }

    static func photo(path: String) async throws -> Data {
        try await supabase.storage.from("social-meals").download(path: path, cacheNonce: UUID().uuidString)
    }

    static func ownProfile() async throws -> SocialCook? {
        let rows: [SocialCook] = try await supabase.from("my_social_profile")
            .select(cookColumns).limit(1).execute().value
        return rows.first
    }

    static func bookmarkedRecipes() async throws -> [SharedRecipeSummary] {
        let rows: [BookmarkSummary] = try await supabase.from("social_bookmarks")
            .select("recipe:social_recipes!inner(id,title)")
            .order("saved_at", ascending: false)
            .order("recipe_id", ascending: false)
            .execute().value
        return rows.map(\.recipe)
    }

    static func isBookmarked(_ id: UUID) async throws -> Bool {
        let rows: [BookmarkID] = try await supabase.from("social_bookmarks")
            .select("recipe_id").eq("recipe_id", value: id.uuidString)
            .limit(1).execute().value
        return !rows.isEmpty
    }

    static func setBookmark(_ id: UUID, saved: Bool) async throws {
        let userID = try await supabase.auth.session.user.id
        if saved {
            _ = try await supabase.from("social_bookmarks")
                .upsert(["user_id": userID.uuidString, "recipe_id": id.uuidString],
                        onConflict: "user_id,recipe_id", returning: .minimal, ignoreDuplicates: true)
                .execute()
        } else {
            _ = try await supabase.from("social_bookmarks").delete(returning: .minimal)
                .eq("user_id", value: userID.uuidString).eq("recipe_id", value: id.uuidString)
                .execute()
        }
    }

    private nonisolated struct BookmarkSummary: Decodable, Sendable {
        let recipe: SharedRecipeSummary
    }

    private nonisolated struct BookmarkID: Decodable, Sendable {
        let recipe_id: UUID
    }
}

nonisolated struct SocialAccessDecision: Decodable, Sendable {
    let status: String

    var grantsAccess: Bool { status == "eligible" }
}

/// Off in all builds unless explicitly enabled for a database that has the
/// migration and appropriate test data. Separate from the old prototype flag.
enum SocialFeedAvailability {
    static var isEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "UNI_SOCIAL_FEED") as? String == "YES"
    }

    static var canShowPublisher: Bool {
        isEnabled && Bundle.main.object(forInfoDictionaryKey: "UNI_SOCIAL_MEAL_PUBLISH") as? String == "YES"
    }
}
