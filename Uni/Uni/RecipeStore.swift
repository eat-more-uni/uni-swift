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
        var saved = try await apiClient.update(recipe)
        saved.folderCount = recipe.folderCount
        if let index = recipes.firstIndex(where: { $0.id == saved.id }) {
            recipes[index] = saved
            recipes.sort { $0.updatedAt > $1.updatedAt }
        }
    }
}
