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

private actor Counter {
    private(set) var value = 0

    func bump() { value += 1 }
}

private enum KitchenEditFixture: String {
    case leavesQuery = "leaves-query.example.test"
    case joinsQuery = "joins-query.example.test"
    case movesToTop = "moves-to-top.example.test"

    var savedRecipe: Recipe {
        switch self {
        case .leavesQuery: recipe(1, title: "Onion", updated: 30, version: 2)
        case .joinsQuery: recipe(1, title: "Basil onion", updated: 30, version: 2)
        case .movesToTop: recipe(1, title: "Soup one", updated: 30, version: 2)
        }
    }

    @MainActor
    func makeClient() -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UpdateURLProtocol.self]
        return APIClient(
            baseURL: URL(string: "https://\(rawValue)")!,
            session: URLSession(configuration: configuration),
            accessToken: { "token" }
        )
    }
}

private final class UpdateURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, let host = url.host,
              let fixture = KitchenEditFixture(rawValue: host), request.httpMethod == "PUT" else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let saved = fixture.savedRecipe
        guard url.path == "/v1/recipes/\(saved.id.uuidString)" else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let body: Data
        do {
            body = try JSONEncoder().encode(saved)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func summary(_ json: String) -> KitchenSummary {
    try! JSONDecoder().decode(KitchenSummary.self, from: Data(json.utf8))
}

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
    counts: @escaping (UUID, KitchenRequest) async throws -> KitchenSummary = { _, _ in emptySummary },
    apiClient: APIClient = APIClient(baseURL: URL(string: "https://example.test")!),
    pages: @escaping (UUID, KitchenRequest) async throws -> KitchenPage
) -> RecipeStore {
    RecipeStore(
        apiClient: apiClient,
        recipes: recipes,
        kitchenAccountID: account,
        fetchKitchenPage: pages,
        fetchKitchenSummary: counts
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
        let calls = Counter()
        let model = store { _, request in
            await calls.bump()
            return request.cursor == nil ? page([one, two], next: two) : page([two, recipe(3, title: "Basil")])
        }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        await model.loadMoreKitchenRecipes(in: slot)?.value
        let ids = model.kitchenRecipes(in: slot).map(\.id)
        #expect(ids.count == 3)
        #expect(Set(ids).count == 3)
        #expect(await calls.value == 2)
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
            fetchKitchenPage: { _, _ in page([far]) },
            fetchKitchenSummary: { _, _ in emptySummary }
        )
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        let opened = try await model.recipe(id: far.id)
        #expect(opened.id == far.id)
        #expect(model.cachedRecipe(id: far.id)?.id == far.id)
        #expect(model.recipes.isEmpty)
    }

    @Test func loaded_and_server_results_agree_for_title_tag_ingredient_and_multi_tag_queries() async {
        let corpus = [
            recipe(1, title: "Basil soup", tags: ["Vegan", "Quick"]),
            recipe(2, title: "Stew", tags: ["vegan", "QUICK"], ingredients: ["fresh BASIL"]),
            recipe(3, title: "Tart", tags: ["vegan", "quick", "basil"]),
            recipe(4, title: "Basil pie", tags: ["vegan"]),
            recipe(5, title: "Onion", tags: ["vegan", "quick"]),
        ]
        let expected = [3, 2, 1].map { corpus[$0 - 1] }
        let model = store(recipes: corpus) { _, _ in page(expected) }
        let slot = UUID()
        let query = KitchenQuery(search: "BASIL", tags: ["vegan", "Quick"])
        let task = model.startKitchenQuery(query, in: slot)
        let beforeServer = model.kitchenRecipes(in: slot).map(\.id)
        await task?.value
        #expect(beforeServer == expected.map(\.id))
        #expect(model.kitchenRecipes(in: slot).map(\.id) == beforeServer)
    }

    @Test func edit_that_leaves_the_query_is_removed_and_the_query_refreshes() async throws {
        let basil = recipe(1, title: "Basil")
        let client = KitchenEditFixture.leavesQuery.makeClient()
        let pageCalls = Counter()
        let countCalls = Counter()
        let model = store(
            recipes: [basil],
            counts: { _, _ in
                await countCalls.bump()
                return emptySummary
            },
            apiClient: client
        ) { _, request in
            await pageCalls.bump()
            let call = await pageCalls.value
            return page(call > 1 ? [] : [basil])
        }
        let slot = UUID()
        let query = KitchenQuery(search: "basil")
        await model.startKitchenQuery(query, in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [basil.id])
        try await model.update(basil)
        #expect(model.kitchenRecipes(in: slot).isEmpty)
        await model.startKitchenQuery(query, in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).isEmpty)
        #expect(await pageCalls.value == 2)
        #expect(await countCalls.value == 2)
    }

    @Test func edit_that_joins_the_query_shows_before_the_server_answers() async throws {
        let onion = recipe(1, title: "Onion")
        let fixture = KitchenEditFixture.joinsQuery
        let edited = fixture.savedRecipe
        let client = fixture.makeClient()
        let pageCalls = Counter()
        let model = store(recipes: [onion], apiClient: client) { _, _ in
            await pageCalls.bump()
            let call = await pageCalls.value
            return page(call > 1 ? [edited] : [])
        }
        let slot = UUID()
        let query = KitchenQuery(search: "basil")
        await model.startKitchenQuery(query, in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).isEmpty)
        try await model.update(onion)
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [onion.id])
        await model.startKitchenQuery(query, in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [onion.id])
        #expect(model.kitchenRecipes(in: slot).first?.title == "Basil onion")
    }

    @Test func edited_recipe_moves_to_the_top_of_a_loaded_query() async throws {
        let older = recipe(1, title: "Soup one")
        let newer = recipe(2, title: "Soup two")
        let fixture = KitchenEditFixture.movesToTop
        let edited = fixture.savedRecipe
        let client = fixture.makeClient()
        let pageCalls = Counter()
        let model = store(recipes: [older, newer], apiClient: client) { _, _ in
            await pageCalls.bump()
            let call = await pageCalls.value
            return page(call > 1 ? [edited, newer] : [newer, older])
        }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "soup"), in: slot)?.value
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [newer.id, older.id])
        try await model.update(older)
        #expect(model.kitchenRecipes(in: slot).map(\.id) == [older.id, newer.id])
    }

    @Test func first_page_stores_the_summary_and_chips_group_by_the_case_key() async {
        let counts = summary(
            #"{"tags":[{"name":"Straße","recipe_count":2},{"name":"STRASSE","recipe_count":1},{"name":"ıspanak","recipe_count":1},{"name":"ISPANAK","recipe_count":1}],"folders":[]}"#
        )
        let model = store(counts: { _, _ in counts }) { _, _ in page([recipe(1, title: "Basil")]) }
        let slot = UUID()
        await model.startKitchenQuery(KitchenQuery(search: "basil"), in: slot)?.value
        let stored = model.kitchenState(in: slot)?.summary
        #expect(stored == counts)
        let ids = stored?.tags.map(\.id) ?? []
        #expect(ids[0] == ids[1])
        #expect(ids[2] != ids[3])
        #expect(ids[0] != ids[2])
    }
}
