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
    private(set) var folders: [Folder] = []
    private(set) var loadState = LoadState.idle
    private(set) var coverRefreshIDs: [UUID: UUID] = [:]
    /// Recipes with their ingredients and instructions, as last fetched. The
    /// library leaves those out, so these let a recipe reopen without waiting.
    private var detailedRecipes: [UUID: Recipe] = [:]
    private let apiClient: APIClient
    private let loadLibrary: () async throws -> ([Recipe], [Folder])
    private let fetchRecipe: (UUID) async throws -> Recipe
    private let importURL: ((String) async throws -> ImportedRecipe)?
    private let sleep: (Duration) async throws -> Void
    private let ensuresPermanentFolders: Bool
    private let writeFolderMembership: ((UUID, UUID, Bool) async throws -> Void)?
    private var offlineCache: OfflineRecipeCache?
    private var detailPrefetch: Task<Void, Never>?
    private var coverPrefetch: Task<Void, Never>?
    private(set) var offlineDisabledFolderIDs: Set<UUID> = []
    private(set) var offlineDataOffloaded = false

    init() {
        apiClient = APIClient(baseURL: Secrets.apiBaseURL)
        loadLibrary = RecipeStore.fetchLibrary
        fetchRecipe = RecipeStore.fetchRecipe
        importURL = nil
        sleep = { try await Task.sleep(for: $0) }
        ensuresPermanentFolders = true
        writeFolderMembership = nil
    }

    init(
        apiClient: APIClient,
        recipes: [Recipe] = [],
        folders: [Folder] = [],
        loadLibrary: @escaping () async throws -> ([Recipe], [Folder]) = RecipeStore.fetchLibrary,
        fetchRecipe: @escaping (UUID) async throws -> Recipe = RecipeStore.fetchRecipe,
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        importURL: ((String) async throws -> ImportedRecipe)? = nil,
        writeFolderMembership: ((UUID, UUID, Bool) async throws -> Void)? = nil
    ) {
        self.apiClient = apiClient
        self.recipes = recipes
        self.folders = folders
        self.loadLibrary = loadLibrary
        self.fetchRecipe = fetchRecipe
        self.sleep = sleep
        self.importURL = importURL
        ensuresPermanentFolders = false
        self.writeFolderMembership = writeFolderMembership
    }

    func load() async {
        let previousLoadState = loadState
        if case .loaded = loadState {
            // Keep the list alive while its refresh task is running.
        } else {
            loadState = .loading
        }

        if ensuresPermanentFolders, offlineCache == nil,
           let id = try? await userID() {
            let cache = OfflineRecipeCache(userID: id)
            offlineCache = cache
            CoverImageCache.shared.configure(cache: cache)
            offlineDisabledFolderIDs = await cache.disabledFolders()
            let snapshot = await cache.load()
            if let library = snapshot.0 {
                recipes = library.recipes
                folders = FolderOrdering.visible(library.folders)
                detailedRecipes = Dictionary(uniqueKeysWithValues: snapshot.1.map { ($0.id, $0) })
                loadState = .loaded
            }
        }

        do {
            let loaded = try await loadLibraryWithRetry()
            let previousVersions = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0.version) })
            for recipe in loaded.0 where previousVersions[recipe.id] != recipe.version {
                coverRefreshIDs[recipe.id] = UUID()
            }
            recipes = loaded.0
            folders = FolderOrdering.visible(loaded.1)
            loadState = .loaded
            if let offlineCache { await offlineCache.save(offlineLibrary) }
            if ensuresPermanentFolders {
                Task { try? await createMissingPermanentFolders() }
                startPrefetch()
            }
        } catch is CancellationError {
            if case .loaded = loadState {} else { loadState = previousLoadState }
        } catch let error as URLError where error.code == .cancelled {
            if case .loaded = loadState {} else { loadState = previousLoadState }
        } catch {
            if case .loaded = loadState { return }
            let recipeError = RecipeError.wrapping(error)
            if case .offline = recipeError {
                loadState = .offline
            } else {
                loadState = .failed(recipeError)
            }
        }
    }

    private func loadLibraryWithRetry() async throws -> ([Recipe], [Folder]) {
        var retryCount = 0

        while true {
            do {
                return try await loadLibrary()
            } catch let error as PostgrestError
                where error.code == "PGRST303" && retryCount < 2 {
                retryCount += 1
                try await sleep(.seconds(retryCount))
            }
        }
    }

    private static func fetchLibrary() async throws -> ([Recipe], [Folder]) {
        async let recipes: [Recipe] = supabase
            .from("recipes")
            .select(
                "*, recipe_folders(folder_id), tags:recipe_tags(name), "
                    + "ingredients:recipe_ingredients(*)"
            )
            .order("updated_at", ascending: false)
            .execute()
            .value
        async let folders: [Folder] = supabase
            .from("folders")
            .select()
            .order("name")
            .execute()
            .value
        return try await (recipes, folders)
    }

    func findAnnotations(in draft: RecipeWrite) async throws -> [FoundAnnotation] {
        try await apiClient.findAnnotations(in: draft)
    }

    func update(_ recipe: Recipe) async throws {
        let saved = try await apiClient.update(recipe)
        merge(saved)
    }

    func recipe(id: UUID) async throws -> Recipe {
        do {
            let recipe = try await fetchRecipe(id)
            detailedRecipes[id] = recipe
            if let offlineCache { await offlineCache.saveDetail(recipe) }
            return recipe
        } catch {
            if let cached = cachedRecipe(id: id) { return cached }
            throw RecipeError.wrapping(error)
        }
    }

    func setOfflineCaching(_ enabled: Bool, for folder: Folder) async {
        guard let offlineCache else { return }
        if enabled {
            offlineDisabledFolderIDs.remove(folder.id)
        } else {
            offlineDisabledFolderIDs.insert(folder.id)
        }
        await offlineCache.setCaching(enabled, for: folder.id, library: offlineLibrary)
        if enabled {
            offlineDataOffloaded = false
            CoverImageCache.shared.clear()
            startPrefetch()
        }
    }

    func offloadOfflineData() async {
        detailPrefetch?.cancel()
        coverPrefetch?.cancel()
        await offlineCache?.offload()
        CoverImageCache.shared.clear()
        offlineDataOffloaded = true
    }

    func eraseOfflineData() async {
        detailPrefetch?.cancel()
        coverPrefetch?.cancel()
        await offlineCache?.erase()
        CoverImageCache.shared.clear()
    }

    private var offlineLibrary: OfflineRecipeCache.Library {
        .init(recipes: recipes, folders: folders)
    }

    private func persistLibrary() {
        guard let offlineCache else { return }
        let library = offlineLibrary
        Task { await offlineCache.save(library) }
    }

    private func startPrefetch() {
        detailPrefetch?.cancel()
        coverPrefetch?.cancel()
        let eligible = recipes.filter {
            $0.folderIDs.isEmpty || $0.folderIDs.contains { !offlineDisabledFolderIDs.contains($0) }
        }
        detailPrefetch = Task {
            for summary in eligible {
                guard !Task.isCancelled else { return }
                if let detail = cachedRecipe(id: summary.id) {
                    if let offlineCache { await offlineCache.saveDetail(detail) }
                } else {
                    do {
                        _ = try await recipe(id: summary.id)
                    } catch {
                        return
                    }
                }
            }
        }
        coverPrefetch = Task {
            for summary in eligible {
                guard !Task.isCancelled else { return }
                if let path = summary.coverPath {
                    _ = await CoverImageCache.shared.load(
                        CoverImageRequest(path: path, refreshID: coverRefreshID(for: summary.id))
                    )
                }
            }
        }
    }

    /// The recipe with the ingredients and instructions it had when last
    /// fetched, or nil if it hasn't been fetched since it last changed.
    /// Everything else comes from the library, which stays current.
    func cachedRecipe(id: UUID) -> Recipe? {
        guard let detailed = detailedRecipes[id] else { return nil }
        guard var current = recipes.first(where: { $0.id == id }) else { return detailed }
        guard current.version == detailed.version else { return nil }
        current.ingredients = detailed.ingredients
        current.instructions = detailed.instructions
        return current
    }

    private static func fetchRecipe(id: UUID) async throws -> Recipe {
        let loaded: [Recipe] = try await supabase
            .from("recipes")
            .select(
                "*, ingredients:recipe_ingredients(*), "
                    + "instructions:recipe_instructions(*, annotations:instruction_annotations(*)), "
                    + "tags:recipe_tags(name), "
                    + "recipe_folders(folder_id)"
            )
            .eq("id", value: id.uuidString)
            .limit(1)
            .execute()
            .value
        guard let recipe = loaded.first else {
            throw URLError(.fileDoesNotExist)
        }
        return recipe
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

    func tagSuggestions(matching query: String, excluding selected: [String]) -> [String] {
        let needle = query.trimmed
        guard !needle.isEmpty else { return [] }

        let excluded = Set(selected.map { $0.lowercased() })
        var suggestions: [String: String] = [:]
        for tag in recipes.flatMap(\.tags) {
            let key = tag.lowercased()
            if !excluded.contains(key),
               tag.localizedCaseInsensitiveContains(needle) {
                suggestions[key] = suggestions[key] ?? tag
            }
        }
        return suggestions.values.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    /// The most useful library filters: frequent tags first, with the most
    /// recently used tag breaking ties because recipes are newest-first.
    func topTags(limit: Int = 8) -> [String] {
        struct Rank {
            let name: String
            var count: Int
            let firstSeen: Int
        }

        guard limit > 0 else { return [] }
        var ranks: [String: Rank] = [:]
        for (recipeIndex, recipe) in recipes.enumerated() where recipe.status == .published {
            var counted: Set<String> = []
            for tag in recipe.tags {
                let key = tag.lowercased()
                guard counted.insert(key).inserted else { continue }
                if var rank = ranks[key] {
                    rank.count += 1
                    ranks[key] = rank
                } else {
                    ranks[key] = Rank(name: tag, count: 1, firstSeen: recipeIndex)
                }
            }
        }

        return ranks.values.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.firstSeen != $1.firstSeen { return $0.firstSeen < $1.firstSeen }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        .prefix(limit)
        .map(\.name)
    }

    func importRecipe(from url: String) async throws -> ImportedRecipe {
        if let importURL { return try await importURL(url) }
        return try await apiClient.importRecipe(from: url)
    }

    func importRecipe(text: String, sourceURL: String?) async throws -> ImportedRecipe {
        try await apiClient.importRecipe(text: text, sourceURL: sourceURL)
    }

    func importCover(from url: String) async throws -> ImportedCover {
        try await apiClient.importCover(from: url)
    }

    func delete(_ recipe: Recipe) async throws {
        try await apiClient.delete(id: recipe.id, expectedVersion: recipe.version)
        recipes.removeAll { $0.id == recipe.id }
        detailedRecipes[recipe.id] = nil
        persistLibrary()
    }

    func coverRefreshID(for recipeID: UUID) -> UUID {
        coverRefreshIDs[recipeID] ?? recipeID
    }

    func uploadCover(_ data: Data, for recipe: Recipe) async throws -> String {
        let path = CoverUpload.path(userID: try await userID(), recipeID: recipe.id)
        _ = try await NetworkRetry.run {
            try await supabase.storage
                .from("recipe-covers")
                .upload(
                    path,
                    data: data,
                    options: .init(contentType: "image/jpeg", upsert: true)
                )
        }

        if recipe.coverPath == nil {
            do {
                try await updateCoverPath(path, recipeID: recipe.id)
            } catch {
                _ = try? await supabase.storage.from("recipe-covers").remove(paths: [path])
                throw error
            }
        }

        setCoverPath(path, recipeID: recipe.id)
        return path
    }

    func removeCover(from recipe: Recipe) async throws {
        guard let path = recipe.coverPath else { return }
        try await supabase.storage.from("recipe-covers").remove(paths: [path])
        try await updateCoverPath(nil, recipeID: recipe.id)
        setCoverPath(nil, recipeID: recipe.id)
    }

    func loadFolders() async throws {
        do {
            let loaded: [Folder] = try await supabase
                .from("folders")
                .select()
                .order("name")
                .execute()
                .value
            folders = FolderOrdering.visible(loaded)
            try await createMissingPermanentFolders()
            persistLibrary()
        } catch {
            throw FolderError.wrapping(error)
        }
    }

    @discardableResult
    func createFolder(named name: String) async throws -> Folder {
        guard name.trimmed.caseInsensitiveCompare("Draft") != .orderedSame else {
            throw FolderError.reservedName
        }
        guard PermanentFolderKind(rawValue: name.trimmed.lowercased()) == nil else {
            throw FolderError.permanentFolder
        }
        do {
            let folder: Folder = try await supabase
                .from("folders")
                .insert(FolderWrite(userID: try userID(), name: name.trimmed))
                .select()
                .single()
                .execute()
                .value
            folders.append(folder)
            sortFolders()
            persistLibrary()
            return folder
        } catch {
            throw FolderError.wrapping(error)
        }
    }

    func renameFolder(_ folder: Folder, to name: String) async throws {
        guard !folder.isPermanent else { throw FolderError.permanentFolder }
        guard name.trimmed.caseInsensitiveCompare("Draft") != .orderedSame else {
            throw FolderError.reservedName
        }
        guard PermanentFolderKind(rawValue: name.trimmed.lowercased()) == nil else {
            throw FolderError.permanentFolder
        }
        do {
            let renamed: Folder = try await supabase
                .from("folders")
                .update(FolderRename(name: name.trimmed))
                .eq("id", value: folder.id.uuidString)
                .select()
                .single()
                .execute()
                .value
            folders.removeAll { $0.id == folder.id }
            folders.append(renamed)
            sortFolders()
            persistLibrary()
        } catch {
            throw FolderError.wrapping(error)
        }
    }

    func deleteFolder(_ folder: Folder) async throws {
        guard !folder.isPermanent else { throw FolderError.permanentFolder }
        do {
            try await supabase
                .from("folders")
                .delete()
                .eq("id", value: folder.id.uuidString)
                .execute()
            folders.removeAll { $0.id == folder.id }
            for index in recipes.indices {
                recipes[index].folderIDs.removeAll { $0 == folder.id }
            }
            persistLibrary()
        } catch {
            throw FolderError.wrapping(error)
        }
    }

    /// Moves recipes out of `source` and into `destination`, leaving any
    /// that are already in `destination` there.
    func move(_ moving: [Recipe], from source: Folder, to destination: Folder) async throws {
        for step in FolderMove.steps(moving: moving, from: source, to: destination) {
            try await setFolder(step.folderID, for: step.recipeID, assigned: step.assigned)
        }
    }

    /// Files recipes into `destination` as well as wherever they already are.
    func add(_ adding: [Recipe], to destination: Folder) async throws {
        for step in FolderMove.steps(adding: adding, to: destination) {
            try await setFolder(step.folderID, for: step.recipeID, assigned: step.assigned)
        }
    }

    func setFolder(_ folderID: UUID, for recipeID: UUID, assigned: Bool) async throws {
        do {
            if let writeFolderMembership {
                try await writeFolderMembership(folderID, recipeID, assigned)
            } else {
                try await persistFolderMembership(folderID, recipeID, assigned)
            }

            guard let index = recipes.firstIndex(where: { $0.id == recipeID }) else { return }
            if assigned {
                if !recipes[index].folderIDs.contains(folderID) {
                    recipes[index].folderIDs.append(folderID)
                }
            } else {
                recipes[index].folderIDs.removeAll { $0 == folderID }
            }
            persistLibrary()
        } catch {
            throw FolderError.wrapping(error)
        }
    }

    private func persistFolderMembership(_ folderID: UUID, _ recipeID: UUID, _ assigned: Bool) async throws {
        if assigned {
            do {
                try await supabase
                    .from("recipe_folders")
                    .insert(
                        RecipeFolderWrite(
                            recipeID: recipeID,
                            folderID: folderID,
                            userID: try userID()
                        )
                    )
                    .execute()
            } catch let error as PostgrestError where error.code == "23505" {
                // Already filed there, perhaps from another device.
            }
        } else {
            try await supabase
                .from("recipe_folders")
                .delete()
                .eq("recipe_id", value: recipeID.uuidString)
                .eq("folder_id", value: folderID.uuidString)
                .execute()
        }
    }

    private func merge(_ recipe: Recipe) {
        var saved = recipe
        saved.folderIDs = recipes.first(where: { $0.id == saved.id })?.folderIDs ?? []
        recipes.removeAll { $0.id == saved.id }
        recipes.append(saved)
        recipes.sort { $0.updatedAt > $1.updatedAt }
        persistLibrary()
    }

    private func sortFolders() {
        folders = FolderOrdering.sorted(folders)
    }

    private func createMissingPermanentFolders() async throws {
        let missing = PermanentFolderKind.allCases.filter { kind in
            !folders.contains { $0.permanentKind == kind }
        }
        guard !missing.isEmpty else {
            sortFolders()
            return
        }

        for kind in missing {
            let folder: Folder = try await supabase
                .from("folders")
                .insert(FolderWrite(userID: try userID(), name: kind.name))
                .select()
                .single()
                .execute()
                .value
            folders.append(folder)
        }
        sortFolders()
        persistLibrary()
    }

    private func updateCoverPath(_ path: String?, recipeID: UUID) async throws {
        try await supabase
            .from("recipes")
            .update(CoverPathWrite(coverPath: path))
            .eq("id", value: recipeID.uuidString)
            .execute()
    }

    private func setCoverPath(_ path: String?, recipeID: UUID) {
        let oldPath = recipes.first(where: { $0.id == recipeID })?.coverPath
        if let index = recipes.firstIndex(where: { $0.id == recipeID }) {
            recipes[index].coverPath = path
        }
        coverRefreshIDs[recipeID] = UUID()
        if let offlineCache {
            Task {
                if let oldPath { await offlineCache.removeCover(path: oldPath) }
                if let path { await offlineCache.removeCover(path: path) }
            }
        }
        CoverImageCache.shared.clear()
        persistLibrary()
    }

    private func userID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }
}

/// The membership changes that move or copy recipes between folders.
nonisolated enum FolderMove {
    struct Step: Equatable {
        let recipeID: UUID
        let folderID: UUID
        let assigned: Bool
    }

    static func steps(moving recipes: [Recipe], from source: Folder, to destination: Folder) -> [Step] {
        recipes.flatMap { recipe in
            var steps: [Step] = []
            if !recipe.folderIDs.contains(destination.id) {
                steps.append(Step(recipeID: recipe.id, folderID: destination.id, assigned: true))
            }
            steps.append(Step(recipeID: recipe.id, folderID: source.id, assigned: false))
            return steps
        }
    }

    static func steps(adding recipes: [Recipe], to destination: Folder) -> [Step] {
        recipes
            .filter { !$0.folderIDs.contains(destination.id) }
            .map { Step(recipeID: $0.id, folderID: destination.id, assigned: true) }
    }
}

nonisolated enum FolderError: Error {
    case duplicateName
    case permanentFolder
    case reservedName
    case unknown(Error)

    static func wrapping(_ error: Error) -> FolderError {
        if let folderError = error as? FolderError {
            return folderError
        }
        if (error as? PostgrestError)?.code == "23505" {
            return .duplicateName
        }
        return .unknown(error)
    }
}

extension FolderError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .duplicateName:
            "You already have a folder with that name."
        case .permanentFolder:
            "Saved is a permanent folder."
        case .reservedName:
            "Drafts are managed from the New menu."
        case .unknown(let error):
            error.localizedDescription
        }
    }
}

nonisolated struct FolderWrite: Encodable {
    let userID: UUID
    let name: String

    private enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case name
    }
}

nonisolated private struct FolderRename: Encodable {
    let name: String
}

nonisolated struct RecipeFolderWrite: Encodable {
    let recipeID: UUID
    let folderID: UUID
    let userID: UUID

    private enum CodingKeys: String, CodingKey {
        case recipeID = "recipe_id"
        case folderID = "folder_id"
        case userID = "user_id"
    }
}

nonisolated private struct CoverPathWrite: Encodable {
    let coverPath: String?

    private enum CodingKeys: String, CodingKey {
        case coverPath = "cover_path"
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(coverPath, forKey: .coverPath)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
