import Foundation
import Testing
@testable import Uni

private let ownerID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let folderID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!

private func recipe(
    _ number: Int,
    status: String = "published",
    folders: [UUID] = [],
    updated: Int? = nil
) -> Recipe {
    let id = UUID(uuidString: String(format: "20000000-0000-0000-0000-%012d", number))!
    let stamp = String(format: "2026-12-01T00:00:%02dZ", updated ?? number)
    let links = folders.map { #"{"folder_id":"\#($0)"}"# }.joined(separator: ",")
    let json = #"{"id":"\#(id)","user_id":"\#(ownerID)","title":"Recipe \#(number)","status":"\#(status)","version":1,"created_at":"\#(stamp)","updated_at":"\#(stamp)","ingredients":[],"tags":[],"recipe_folders":[\#(links)]}"#
    return try! JSONDecoder().decode(Recipe.self, from: Data(json.utf8))
}

private func page(_ recipes: [Recipe], next: Recipe? = nil) -> KitchenPage {
    let cursor = next.map { #"{"updated_at":"\#($0.updatedAt)","id":"\#($0.id)"}"# } ?? "null"
    let rows = try! JSONEncoder().encode(recipes)
    let json = #"{"recipes":\#(String(decoding: rows, as: UTF8.self)),"next_cursor":\#(cursor)}"#
    return try! JSONDecoder().decode(KitchenPage.self, from: Data(json.utf8))
}

private func folderSummary(count: Int) -> KitchenSummary {
    let json = #"{"tags":[],"folders":[{"id":"\#(folderID)","name":"Dinners","recipe_count":\#(count)}]}"#
    return try! JSONDecoder().decode(KitchenSummary.self, from: Data(json.utf8))
}

private let emptySummary = try! JSONDecoder().decode(
    KitchenSummary.self,
    from: Data(#"{"tags":[],"folders":[]}"#.utf8)
)

@MainActor
private func store(
    recipes: [Recipe] = [],
    counts: @escaping (UUID, KitchenRequest) async throws -> KitchenSummary = { _, _ in emptySummary },
    writeFolder: @escaping (UUID, UUID, Bool) async throws -> Void = { _, _, _ in },
    pages: @escaping (UUID, KitchenRequest) async throws -> KitchenPage
) -> RecipeStore {
    RecipeStore(
        apiClient: APIClient(baseURL: URL(string: "https://example.test")!),
        recipes: recipes,
        kitchenAccountID: { ownerID },
        fetchKitchenPage: pages,
        fetchKitchenSummary: counts,
        writeFolderMembership: writeFolder
    )
}

@MainActor
struct KitchenConsumerTests {
    @Test func footer_separates_loading_failure_more_and_settled() async {
        #expect(KitchenPageFooter.mode(for: nil) == .hidden)
        let failing = store { _, _ in throw URLError(.notConnectedToInternet) }
        let slot = UUID()
        await failing.startKitchenQuery(KitchenQuery(status: .draft), in: slot)?.value
        #expect(KitchenPageFooter.mode(for: failing.kitchenState(in: slot)) == .failed)
        #expect(failing.kitchenState(in: slot)?.isSettledEmpty == false)

        let empty = store { _, _ in page([]) }
        await empty.startKitchenQuery(KitchenQuery(status: .draft), in: slot)?.value
        #expect(KitchenPageFooter.mode(for: empty.kitchenState(in: slot)) == .hidden)
        #expect(empty.kitchenState(in: slot)?.isSettledEmpty == true)

        let late = recipe(1, status: "draft")
        let more = store { _, _ in page([late], next: recipe(2, status: "draft")) }
        await more.startKitchenQuery(KitchenQuery(status: .draft), in: slot)?.value
        #expect(KitchenPageFooter.mode(for: more.kitchenState(in: slot)) == .loadMore)
        #expect(more.kitchenState(in: slot)?.isSettledEmpty == false)
    }

    @Test func loading_is_not_settled_empty() async {
        let gate = AsyncStream<Void>.makeStream()
        let model = store { _, _ in
            for await _ in gate.stream {}
            return page([])
        }
        let slot = UUID()
        let task = model.startKitchenQuery(KitchenQuery(status: .draft), in: slot)
        #expect(KitchenPageFooter.mode(for: model.kitchenState(in: slot)) == .loading)
        #expect(model.kitchenState(in: slot)?.isSettledEmpty == false)
        gate.continuation.finish()
        await task?.value
    }

    @Test func retry_after_failure_recovers_into_rows() async {
        let draft = recipe(1, status: "draft")
        var online = false
        let model = store { _, _ in
            if !online { throw URLError(.notConnectedToInternet) }
            return page([draft])
        }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(status: .draft), in: slot)?.value
        #expect(model.kitchenState(in: slot)?.isFailed == true)
        online = true
        await model.retryKitchenQuery(in: slot)?.value
        #expect(model.kitchenState(in: slot)?.isFailed == false)
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [draft.id])
    }

    @Test func late_draft_on_page_two_opens_by_id() async {
        let first = recipe(5, status: "draft")
        let late = recipe(1, status: "draft")
        let model = store { _, request in
            request.cursor == nil ? page([first], next: late) : page([late])
        }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(status: .draft), in: slot)?.value
        #expect(model.loadedRecipe(id: late.id) == nil)
        await model.loadMoreKitchenRecipes(in: slot)?.value
        #expect(model.loadedRecipe(id: late.id)?.id == late.id)
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [first.id, late.id])
    }

    @Test func selection_by_id_survives_a_later_page() async {
        let first = recipe(5)
        let late = recipe(1)
        let model = store { _, request in
            request.cursor == nil ? page([first], next: late) : page([late])
        }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(status: .published), in: slot)?.value
        var selected: Set<UUID> = [first.id]
        await model.loadMoreKitchenRecipes(in: slot)?.value
        selected.insert(late.id)
        #expect(selected.compactMap { model.loadedRecipe(id: $0)?.id }.count == 2)
    }

    @Test func filing_a_late_recipe_updates_the_folder_slot_and_count() async throws {
        let late = recipe(1)
        var filed = false
        let model = store(
            recipes: [late],
            counts: { _, _ in folderSummary(count: filed ? 1 : 0) },
            writeFolder: { _, _, _ in filed = true },
            pages: { _, request in
                request.query.folderID == nil || filed ? page(filed ? [recipe(1, folders: [folderID])] : [late]) : page([])
            }
        )
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(folderID: folderID), in: slot)?.value
        #expect(model.kitchenState(in: slot)?.isSettledEmpty == true)
        #expect(model.kitchenState(in: slot)?.summary?.folders.first?.recipeCount == 0)

        try await model.setFolder(folderID, for: late.id, assigned: true)
        await model.refreshKitchenQuery(in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [late.id])
        #expect(model.kitchenState(in: slot)?.summary?.folders.first?.recipeCount == 1)
        #expect(model.kitchenState(in: slot)?.isSettledEmpty == false)
    }

    @Test func removing_from_a_folder_drops_the_row_from_its_slot() async throws {
        let member = recipe(1, folders: [folderID])
        var removed = false
        let model = store(
            recipes: [member],
            counts: { _, _ in folderSummary(count: removed ? 0 : 1) },
            writeFolder: { _, _, _ in removed = true },
            pages: { _, _ in removed ? page([]) : page([member]) }
        )
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(folderID: folderID), in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).count == 1)
        try await model.setFolder(folderID, for: member.id, assigned: false)
        await model.refreshKitchenQuery(in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).isEmpty)
        #expect(model.kitchenState(in: slot)?.isSettledEmpty == true)
        #expect(model.kitchenState(in: slot)?.summary?.folders.first?.recipeCount == 0)
    }

    @Test func independent_slots_keep_separate_pages() async {
        let draft = recipe(1, status: "draft")
        let published = recipe(2)
        let model = store { _, request in
            page(request.query.status == .draft ? [draft] : [published])
        }
        let drafts = UUID()
        let picker = UUID()
        await model.startKitchenQuery(KitchenQuery(status: .draft), in: drafts)?.value
        await model.startKitchenQuery(KitchenQuery(status: .published), in: picker)?.value
        #expect(model.kitchenRecipes(in: drafts).map(\.id) == [draft.id])
        #expect(model.kitchenRecipes(in: picker).map(\.id) == [published.id])
        model.endKitchenQuery(in: drafts)
        #expect(model.kitchenState(in: drafts) == nil)
        #expect(model.kitchenRecipes(in: picker).map(\.id) == [published.id])
    }

    @Test func folderCountIsUnknownUntilSummaryArrivesOrPageSettles() {
        var state = KitchenQueryState(ownerID: ownerID, query: KitchenQuery(folderID: folderID), ids: [])
        #expect(state.folderCount(folderID, loaded: 0) == nil)
        state.phase = .loading
        #expect(state.folderCount(folderID, loaded: 0) == nil)
        state.phase = .failed(.offline)
        #expect(state.folderCount(folderID, loaded: 0) == nil)
        state.phase = .ready
        #expect(state.folderCount(folderID, loaded: 3) == 3)
        state.summary = folderSummary(count: 50)
        #expect(state.folderCount(folderID, loaded: 3) == 50)
        state.phase = .failed(.offline)
        #expect(state.folderCount(folderID, loaded: 0) == 50)
        #expect(state.folderCount(UUID(), loaded: 0) == nil)
    }
}
