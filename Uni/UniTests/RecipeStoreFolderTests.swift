import Foundation
import Supabase
import Testing
@testable import Uni

private let weeknights = folder("00000000-0000-0000-0000-0000000000A1", "Weeknights")
private let baking = folder("00000000-0000-0000-0000-0000000000A2", "Baking")
private let saved = folder("00000000-0000-0000-0000-0000000000A3", "Saved")

private func folder(_ id: String, _ name: String) -> Folder {
    Folder(
        id: UUID(uuidString: id)!,
        userID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        name: name,
        createdAt: "2026-10-01T00:00:00Z"
    )
}

private func recipe(in folders: [Folder]) throws -> Recipe {
    var recipe = try JSONDecoder().decode(Recipe.self, from: Data(#"""
    {"id":"00000000-0000-0000-0000-000000000001",
     "user_id":"00000000-0000-0000-0000-000000000002",
     "title":"Soup", "status":"published", "version":1,
     "created_at":"2026-01-01T00:00:00Z", "updated_at":"2026-01-01T00:00:00Z"}
    """#.utf8))
    recipe.folderIDs = folders.map(\.id)
    return recipe
}

@MainActor
private final class FakeFolderService {
    private(set) var created: [String] = []
    private(set) var renamed: [String] = []
    private(set) var deleted: [UUID] = []
    var failure: Error?

    var writes: Int { created.count + renamed.count + deleted.count }

    var service: FolderService {
        FolderService(
            create: { name in
                self.created.append(name)
                if let failure = self.failure { throw failure }
                return folder("00000000-0000-0000-0000-0000000000B1", name)
            },
            rename: { id, name in
                self.renamed.append(name)
                if let failure = self.failure { throw failure }
                return folder(id.uuidString, name)
            },
            delete: { id in
                self.deleted.append(id)
                if let failure = self.failure { throw failure }
            }
        )
    }
}

@MainActor
struct RecipeStoreFolderTests {
    private let fake = FakeFolderService()

    private func store(recipes: [Recipe] = []) -> RecipeStore {
        RecipeStore(
            apiClient: APIClient(baseURL: URL(string: "https://example.invalid")!, accessToken: { "token" }),
            recipes: recipes,
            folders: [baking, weeknights, saved],
            folderService: fake.service
        )
    }

    @Test func creating_a_folder_trims_its_name_and_keeps_saved_last() async throws {
        let store = store()
        let created = try await store.createFolder(named: "  Desserts \n")
        #expect(created.name == "Desserts")
        #expect(fake.created == ["Desserts"])
        #expect(store.folders.map(\.name) == ["Baking", "Desserts", "Weeknights", "Saved"])
    }

    @Test func renaming_a_folder_trims_its_name_and_resorts() async throws {
        let store = store()
        try await store.renameFolder(baking, to: " Zucchini ")
        #expect(fake.renamed == ["Zucchini"])
        #expect(store.folders.map(\.name) == ["Weeknights", "Zucchini", "Saved"])
        #expect(store.folders.contains { $0.id == baking.id })
    }

    @Test func deleting_a_folder_keeps_its_recipes_and_other_memberships() async throws {
        let store = store(recipes: [try recipe(in: [weeknights, baking])])
        try await store.deleteFolder(weeknights)
        #expect(fake.deleted == [weeknights.id])
        #expect(store.folders.map(\.name) == ["Baking", "Saved"])
        #expect(store.recipes.map(\.folderIDs) == [[baking.id]])
    }

    @Test(arguments: [" draft ", "DRAFT"])
    func the_drafts_name_is_reserved(name: String) async {
        let store = store()
        await #expect { try await store.createFolder(named: name) } throws: { isReservedName($0) }
        await #expect { try await store.renameFolder(baking, to: name) } throws: { isReservedName($0) }
        #expect(fake.writes == 0)
    }

    @Test func the_saved_folder_cannot_be_duplicated_renamed_or_deleted() async {
        let store = store()
        await #expect { try await store.createFolder(named: " saved ") } throws: { isPermanentFolder($0) }
        await #expect { try await store.renameFolder(baking, to: "Saved") } throws: { isPermanentFolder($0) }
        await #expect { try await store.renameFolder(saved, to: "Favorites") } throws: { isPermanentFolder($0) }
        await #expect { try await store.deleteFolder(saved) } throws: { isPermanentFolder($0) }
        #expect(fake.writes == 0)
    }

    @Test func a_duplicate_name_is_explained_and_changes_nothing() async {
        let store = store()
        fake.failure = PostgrestError(code: "23505", message: "duplicate key")
        await #expect { try await store.createFolder(named: "Baking") } throws: { isDuplicateName($0) }
        await #expect { try await store.renameFolder(weeknights, to: "Baking") } throws: { isDuplicateName($0) }
        #expect(store.folders == [baking, weeknights, saved])
    }

    @Test func a_failed_delete_keeps_the_folder_and_its_recipes() async throws {
        let store = store(recipes: [try recipe(in: [weeknights])])
        fake.failure = URLError(.notConnectedToInternet)
        await #expect(throws: FolderError.self) { try await store.deleteFolder(weeknights) }
        #expect(store.folders == [baking, weeknights, saved])
        #expect(store.recipes.map(\.folderIDs) == [[weeknights.id]])
    }
}

private func isReservedName(_ error: Error) -> Bool {
    if case FolderError.reservedName = error { true } else { false }
}

private func isPermanentFolder(_ error: Error) -> Bool {
    if case FolderError.permanentFolder = error { true } else { false }
}

private func isDuplicateName(_ error: Error) -> Bool {
    if case FolderError.duplicateName = error { true } else { false }
}
