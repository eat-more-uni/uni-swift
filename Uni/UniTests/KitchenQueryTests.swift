import Foundation
import Testing
@testable import Uni

private let ownerID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let otherOwnerID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

private func recipe(
    _ number: Int,
    title: String = "Soup",
    tags: [String] = [],
    ingredients: [String] = [],
    owner: UUID = ownerID,
    updated: Int? = nil,
    version: Int = 1
) -> Recipe {
    let id = UUID(uuidString: String(format: "10000000-0000-0000-0000-%012d", number))!
    let stamp = String(format: "2026-12-01T00:00:%02dZ", updated ?? number)
    let ingredientJSON = ingredients.enumerated().map {
        #"{"id":"\#(UUID().uuidString)","recipe_id":"\#(id)","user_id":"\#(owner)","position":\#($0.offset),"text":"\#($0.element)"}"#
    }.joined(separator: ",")
    let tagJSON = tags.map { #"{"name":"\#($0)"}"# }.joined(separator: ",")
    let json = #"{"id":"\#(id)","user_id":"\#(owner)","title":"\#(title)","status":"published","version":\#(version),"created_at":"\#(stamp)","updated_at":"\#(stamp)","ingredients":[\#(ingredientJSON)],"tags":[\#(tagJSON)],"recipe_folders":[]}"#
    return try! JSONDecoder().decode(Recipe.self, from: Data(json.utf8))
}

private func page(_ recipes: [Recipe], next: Recipe? = nil) -> KitchenPage {
    let cursor = next.map { #"{"updated_at":"\#($0.updatedAt)","id":"\#($0.id)"}"# } ?? "null"
    let rows = try! JSONEncoder().encode(recipes)
    let json = #"{"recipes":\#(String(decoding: rows, as: UTF8.self)),"next_cursor":\#(cursor)}"#
    return try! JSONDecoder().decode(KitchenPage.self, from: Data(json.utf8))
}

private let emptySummary = try! JSONDecoder().decode(
    KitchenSummary.self,
    from: Data(#"{"tags":[],"folders":[]}"#.utf8)
)

private actor Gate {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var open = false

    func wait() async {
        if open { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        open = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

@MainActor
private func store(
    recipes: [Recipe] = [],
    account: @escaping () -> UUID? = { ownerID },
    pages: @escaping (UUID, KitchenRequest) async throws -> KitchenPage
) -> RecipeStore {
    RecipeStore(
        apiClient: APIClient(baseURL: URL(string: "https://example.test")!),
        recipes: recipes,
        kitchenAccountID: account,
        fetchKitchenPage: pages,
        fetchKitchenSummary: { _, _ in emptySummary }
    )
}

struct KitchenSearchKeyTests {
    @Test(arguments: [
        ("Straße", "STRASSE", true),
        ("STRASSE", "straße", true),
        ("Straße", "ß", true),
        ("Straße", "ss", true),
        ("Straße", "s", true),
        ("ΟΔΟΣ", "οδος", true),
        ("οδος", "οδός", false),
        ("Cafe\u{301}", "café", true),
        ("café", "cafe", false),
        ("100% real", "100%", true),
        ("100 real", "100%", false),
        ("a_b", "a_b", true),
        ("axb", "a_b", false),
        ("ISPANAK", "ıspanak", false),
        ("ıspanak", "ISPANAK", false),
        ("ıspanak", "ıSPANAK", true),
        ("Ispanak", "ispanak", true),
    ])
    func title_matching_follows_the_server_rule(title: String, search: String, expected: Bool) {
        let query = KitchenQuery(search: search)
        #expect(query.matches(recipe(1, title: title)) == expected)
    }

    @Test func greek_final_sigma_groups_with_sigma() {
        #expect(KitchenSearchKey.make("ΟΔΟΣ") == KitchenSearchKey.make("οδοσ"))
        #expect(KitchenSearchKey.make("οδος") == KitchenSearchKey.make("οδοσ"))
    }

    @Test func capital_sharp_s_matches_ss_and_sharp_s() {
        #expect(KitchenSearchKey.make("ẞ") == KitchenSearchKey.make("ß"))
        #expect(KitchenSearchKey.make("ẞ") == "ss")
    }

    @Test func case_key_ignores_the_device_locale() {
        #expect(KitchenSearchKey.make("I") == "i")
        #expect(KitchenSearchKey.make("ı") == "ı")
    }

    @Test func title_tag_and_ingredient_all_match() {
        let query = KitchenQuery(search: "BASIL")
        #expect(query.matches(recipe(1, title: "Basil soup")))
        #expect(query.matches(recipe(2, tags: ["basil"])))
        #expect(query.matches(recipe(3, ingredients: ["fresh Basil"])))
        #expect(!query.matches(recipe(4, title: "Onion")))
    }

    @Test func selected_tags_are_exact_and_all_required() {
        let query = KitchenQuery(tags: ["Vegan", "QUICK"])
        #expect(query.matches(recipe(1, tags: ["quick", "vegan", "dinner"])))
        #expect(!query.matches(recipe(2, tags: ["vegan"])))
        #expect(!query.matches(recipe(3, tags: ["vegans", "quick"])))
    }
}

@MainActor
struct KitchenStoreTests {
    @Test func loaded_matches_show_before_the_server_answers() async {
        let gate = Gate()
        let local = recipe(1, title: "Basil soup")
        let model = store(recipes: [local, recipe(2, title: "Onion")]) { _, _ in
            await gate.wait()
            return page([local])
        }
        let slot = UUID()
        let task = model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [local.id])
        await gate.release()
        await task?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [local.id])
    }

    @Test func server_pages_append_unseen_ids_without_reordering() async {
        let first = recipe(1, title: "Basil one")
        let late = recipe(9, title: "Basil late", updated: 59)
        let model = store(recipes: [first]) { _, _ in page([late, first]) }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [first.id, late.id])
    }

    @Test func duplicate_ids_across_pages_appear_once() async {
        let one = recipe(1, title: "Basil")
        let two = recipe(2, title: "Basil")
        var calls = 0
        let model = store { _, request in
            calls += 1
            return request.cursor == nil ? page([one, two], next: two) : page([two, recipe(3, title: "Basil")])
        }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        await model.loadMoreKitchenRecipes(in: slot)?.value
        let ids = model.kitchenRecipes(in: slot).map(\.id)
        #expect(ids.count == 3)
        #expect(Set(ids).count == 3)
        #expect(calls == 2)
    }

    @Test func removed_match_is_dropped_when_the_query_settles() async {
        let kept = recipe(1, title: "Basil")
        let removed = recipe(2, title: "Basil")
        let model = store(recipes: [kept, removed]) { _, _ in page([kept]) }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [kept.id])
    }

    @Test func late_response_for_an_old_query_cannot_change_the_new_one() async {
        let slowGate = Gate()
        let slow = recipe(1, title: "Basil")
        let fast = recipe(2, title: "Onion")
        let model = store { _, request in
            if request.query.searchKey == "basil" {
                await slowGate.wait()
                return page([slow])
            }
            return page([fast])
        }
        let slot = UUID()
        let old = model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)
        await model.startKitchenQuery(KitchenQuery(search: "onion"), in: slot)?.value
        await slowGate.release()
        await old?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [fast.id])
    }

    @Test func sign_out_clears_queries_and_ignores_late_pages() async {
        let gate = Gate()
        var account: UUID? = ownerID
        let model = store(account: { account }) { _, _ in
            await gate.wait()
            return page([recipe(1, title: "Basil")])
        }
        let slot = UUID()
        let task = model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)
        account = nil
        await gate.release()
        await task?.value
        #expect(model.kitchenState(in: slot) == nil)
        #expect(model.kitchenRecipes(in: slot).isEmpty)
        #expect(model.recipes.isEmpty)
    }

    @Test func another_account_never_sees_the_previous_accounts_recipes() async {
        var account: UUID? = ownerID
        let mine = recipe(1, title: "Basil")
        let model = store(recipes: [mine], account: { account }) { _, _ in page([]) }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        account = otherOwnerID
        let other = model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)
        #expect(model.kitchenRecipes(in: slot).isEmpty)
        #expect(model.loadedRecipe(id: mine.id) == nil)
        await other?.value
    }

    @Test func rows_owned_by_someone_else_fail_the_page() async {
        let model = store { _, _ in page([recipe(1, title: "Basil", owner: otherOwnerID)]) }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        guard case .failed = model.kitchenState(in: slot)?.phase else {
            Issue.record("expected failure")
            return
        }
        #expect(model.kitchenRecipes(in: slot).isEmpty)
    }

    @Test func offline_failure_keeps_loaded_rows_and_retry_recovers() async {
        let local = recipe(1, title: "Basil")
        var online = false
        let model = store(recipes: [local]) { _, _ in
            if !online { throw URLError(.notConnectedToInternet) }
            return page([local, recipe(2, title: "Basil two")])
        }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        guard case .failed(.offline) = model.kitchenState(in: slot)?.phase else {
            Issue.record("expected offline")
            return
        }
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [local.id])
        online = true
        await model.retryKitchenQuery(in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).count == 2)
    }

    @Test func page_two_recipe_opens_by_id() async throws {
        let far = recipe(7, title: "Basil far")
        let model = RecipeStore(
            apiClient: APIClient(baseURL: URL(string: "https://example.test")!),
            fetchRecipe: { _ in far },
            kitchenAccountID: { ownerID },
            fetchKitchenPage: { _, _ in page([far]) }
        )
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        let opened = try await model.recipe(id: far.id)
        #expect(opened.id == far.id)
        #expect(model.cachedRecipe(id: far.id)?.id == far.id)
        #expect(model.recipes.isEmpty)
    }
}
