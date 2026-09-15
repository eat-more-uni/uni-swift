import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class RecipeStore {
    enum LoadState {
        case idle
        case loading
        case loaded
        case offline
        case failed(RecipeError)
    }

    private(set) var recipes: [Recipe] = []
    private(set) var loadState = LoadState.idle
    private let apiClient: APIClient

    init() {
        apiClient = APIClient(baseURL: Secrets.apiBaseURL)
    }

    init(apiClient: APIClient, recipes: [Recipe] = []) {
        self.apiClient = apiClient
        self.recipes = recipes
    }

    func load() async {
        recipes = []
        loadState = .loading

        do {
            let loaded: [Recipe] = try await supabase
                .from("recipes")
                .select("*, recipe_folders(count)")
                .order("updated_at", ascending: false)
                .execute()
                .value
            recipes = loaded
            loadState = .loaded
        } catch {
            let recipeError = RecipeError.wrapping(error)
            if case .offline = recipeError {
                loadState = .offline
            } else {
                loadState = .failed(recipeError)
            }
        }
    }

    func update(_ recipe: Recipe) async throws {
        let saved = try await apiClient.update(recipe)
        merge(saved)
    }

    func recipe(id: UUID) async throws -> Recipe {
        do {
            let loaded: [Recipe] = try await supabase
                .from("recipes")
                .select(
                    "*, ingredients:recipe_ingredients(*), "
                        + "instructions:recipe_instructions(*), "
                        + "recipe_folders(count)"
                )
                .eq("id", value: id.uuidString)
                .limit(1)
                .execute()
                .value
            guard let recipe = loaded.first else {
                throw URLError(.fileDoesNotExist)
            }
            return recipe
        } catch {
            throw RecipeError.wrapping(error)
        }
    }

    func save(
        id: UUID?,
        expectedVersion: Int?,
        values: RecipeWrite
    ) async throws -> Recipe {
        let saved: Recipe
        if let id, let expectedVersion {
            saved = try await apiClient.update(
                id: id,
                expectedVersion: expectedVersion,
                values: values
            )
        } else {
            saved = try await apiClient.create(values)
        }
        merge(saved)
        return saved
    }

    func delete(_ recipe: Recipe) async throws {
        try await apiClient.delete(id: recipe.id, expectedVersion: recipe.version)
        recipes.removeAll { $0.id == recipe.id }
    }

    private func merge(_ recipe: Recipe) {
        var saved = recipe
        saved.folderCount = recipes.first(where: { $0.id == saved.id })?.folderCount ?? 0
        recipes.removeAll { $0.id == saved.id }
        recipes.append(saved)
        recipes.sort { $0.updatedAt > $1.updatedAt }
    }
}
