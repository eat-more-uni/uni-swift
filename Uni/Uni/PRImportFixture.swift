#if DEBUG && targetEnvironment(simulator)
import Foundation

/// Launch-time test composition. The UI test runner passes
/// `--pr-import-fixture success|cancel`; `UniApp` then builds the ordinary
/// kitchen shell with a seeded library and a stubbed HTTP transport. No view
/// knows about it, so the real controls, `APIClient` and decoding all run.
@MainActor
final class PRImportFixture {
    static let current: PRImportFixture? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--pr-import-fixture") else { return nil }
        guard arguments.indices.contains(flag + 1),
              let mode = PRFixtureURLProtocol.Mode(rawValue: arguments[flag + 1])
        else { fatalError("Expected --pr-import-fixture cancel|success|no-recipe|library") }
        PRFixtureURLProtocol.mode = mode
        return PRImportFixture()
    }()

    /// Nothing in the shell touches the inbox, auth session or profile.
    let services = MainTabServices(
        nextImport: { nil }, savedRecipe: { nil }, clearSavedRecipe: {},
        removeImport: { _ in }, userID: { nil }, profilePhoto: { nil }
    )

    /// The default UI-test dataset. Add data only for a journey that needs
    /// it, and say which journey here.
    /// - `Seeded soup`: one published recipe, so the import journeys can
    ///   assert the library is unchanged after dismiss, cancel and success.
    private(set) lazy var store: RecipeStore = Self.seededStore()

    static func seededStore() -> RecipeStore {
        let soupJSON = #"""
        {"id":"00000000-0000-0000-0000-000000000001",
         "user_id":"00000000-0000-0000-0000-000000000002",
         "title":"Seeded soup", "status":"published", "version":1,
         "created_at":"2026-01-01T00:00:00Z", "updated_at":"2026-01-01T00:00:00Z",
         "ingredients":[{"id":"00000000-0000-0000-0000-000000000011",
                         "recipe_id":"00000000-0000-0000-0000-000000000001",
                         "user_id":"00000000-0000-0000-0000-000000000002",
                         "position":0,"text":"Carrots"}],
         "instructions":[{"id":"00000000-0000-0000-0000-000000000012",
                          "recipe_id":"00000000-0000-0000-0000-000000000001",
                          "user_id":"00000000-0000-0000-0000-000000000002",
                          "position":0,"text":"Chop the carrots."},
                         {"id":"00000000-0000-0000-0000-000000000013",
                          "recipe_id":"00000000-0000-0000-0000-000000000001",
                          "user_id":"00000000-0000-0000-0000-000000000002",
                          "position":1,"text":"Simmer the soup."}],
         "tags":[{"name":"Weeknight"}]}
        """#
        let seed = try! JSONDecoder().decode(Recipe.self, from: Data(soupJSON.utf8))
        let lateDrafts = ProcessInfo.processInfo.arguments.contains("--late-drafts")
        let (baseSeeds, folders) = PRFixtureURLProtocol.mode == .library
            ? Self.kitchenDataset(seed: seed, soupJSON: soupJSON) : ([seed], [])
        let lateRecipes = ProcessInfo.processInfo.arguments.contains("--late-recipe")
        var seeds = baseSeeds
        if lateDrafts, let draft = seeds.first(where: { $0.status == .draft }) {
            seeds.append(Self.lateDraft(like: draft))
        }
        if lateRecipes {
            seeds.append(Self.lateRecipe(soupJSON: soupJSON))
        }
        let state = FixtureLibrary(recipes: seeds, lateDrafts: lateDrafts, lateRecipes: lateRecipes)
        PRFixtureURLProtocol.library = state
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PRFixtureURLProtocol.self]
        return RecipeStore(
            apiClient: APIClient(
                baseURL: URL(string: "https://fixture.invalid")!,
                session: URLSession(configuration: configuration),
                accessToken: { "fixture-token" }
            ),
            recipes: baseSeeds,
            folders: folders,
            loadLibrary: { (state.library(), folders) },
            fetchRecipe: { try state.recipe($0) },
            kitchenAccountID: { seed.userID },
            fetchKitchenPage: { _, request in try state.page(request) },
            fetchKitchenSummary: { _, _ in try state.summary(folders: folders) },
            writeFolderMembership: { folder, recipe, assigned in
                guard folders.contains(where: { $0.id == folder }) else { throw URLError(.fileDoesNotExist) }
                try state.setFolder(folder, for: recipe, assigned: assigned)
            }
        )
    }

    private static func lateDraft(like draft: Recipe) -> Recipe {
        try! JSONDecoder().decode(Recipe.self, from: Data(#"""
        {"id":"00000000-0000-0000-0000-000000000006",
         "user_id":"\#(draft.userID.uuidString)",
         "title":"Late draft", "status":"draft", "version":1,
         "created_at":"2026-01-01T00:00:00Z", "updated_at":"2026-01-01T00:00:00Z"}
        """#.utf8))
    }

    private static func lateRecipe(soupJSON: String) -> Recipe {
        let json = soupJSON
            .replacingOccurrences(of: "000000000001", with: "000000000007")
            .replacingOccurrences(of: "000000000011", with: "000000000071")
            .replacingOccurrences(of: "000000000012", with: "000000000072")
            .replacingOccurrences(of: "000000000013", with: "000000000073")
            .replacingOccurrences(of: "Seeded soup", with: "Late soup")
            .replacingOccurrences(of: "Weeknight", with: "Late")
        return try! JSONDecoder().decode(Recipe.self, from: Data(json.utf8))
    }

    private static func kitchenDataset(seed: Recipe, soupJSON: String) -> ([Recipe], [Folder]) {
        var other = try! JSONDecoder().decode(Recipe.self, from: Data(#"""
        {"id":"00000000-0000-0000-0000-000000000003",
         "user_id":"00000000-0000-0000-0000-000000000002",
         "title":"Seeded toast", "status":"published", "version":1,
         "created_at":"2026-01-01T00:00:00Z", "updated_at":"2026-01-01T00:00:00Z"}
        """#.utf8))
        other.tags = ["Breakfast"]
        let draftJSON = soupJSON
            .replacingOccurrences(of: "000000000001", with: "000000000005")
            .replacingOccurrences(of: "000000000011", with: "000000000051")
            .replacingOccurrences(of: "000000000012", with: "000000000052")
            .replacingOccurrences(of: "000000000013", with: "000000000053")
            .replacingOccurrences(of: "Seeded soup", with: "Fixture draft")
            .replacingOccurrences(of: "published", with: "draft")
        let draft = try! JSONDecoder().decode(Recipe.self, from: Data(draftJSON.utf8))
        let recipes = [seed, other, draft]
        let folders = [try! JSONDecoder().decode(
            Folder.self, from: Data(#"""
            {"id":"00000000-0000-0000-0000-000000000004",
             "user_id":"00000000-0000-0000-0000-000000000002",
             "name":"Fixture favorites","created_at":"2026-01-01T00:00:00Z"}
            """#.utf8)
        )]
        return (recipes, folders)
    }

    private init() {}
}

/// Answers `POST /v1/import` with a production-shaped body, or holds it open
/// until the app cancels. Every other request fails, so nothing can leak out.
/// - `success`: `Fixture noodles`, the draft the success journey edits.
/// - `cancel`: no answer, so the cancel journey can close an import in flight.
nonisolated final class PRFixtureURLProtocol: URLProtocol, @unchecked Sendable {
    enum Mode: String {
        case cancel, success, library
        case noRecipe = "no-recipe"
    }
    nonisolated(unsafe) static var mode = Mode.success
    fileprivate nonisolated(unsafe) static var library: FixtureLibrary?

    private static let body = Data(#"""
    {"source_url":"https://fixture.invalid/recipe","source_name":"Synthetic fixture",
     "title":"Fixture noodles","ingredients":[{"text":"Synthetic noodles"}],
     "instructions":["Stir the synthetic noodles."],"warnings":[]}
    """#.utf8)
    private static let noRecipeBody = Data(#"""
    {"code":"no_recipe_found","message":"No recipe was found in this post. Use Import text to paste the recipe."}
    """#.utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body: Data
        var statusCode = 200
        switch (Self.mode, request.httpMethod, request.url?.path) {
        case (.cancel, "POST", "/v1/import"):
            return
        case (.success, "POST", "/v1/import"):
            body = Self.body
        case (.noRecipe, "POST", "/v1/import"):
            body = Self.noRecipeBody
            statusCode = 422
        case (.library, "PUT", let path?) where path.hasPrefix("/v1/recipes/"):
            guard let id = request.url.flatMap({ UUID(uuidString: $0.lastPathComponent) }),
                  let input = try? requestBody(), let library = Self.library,
                  let updated = try? library.update(id, with: input) else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotParseResponse))
                return
            }
            body = updated
        case (.library, "DELETE", let path?) where path.hasPrefix("/v1/recipes/"):
            guard let id = request.url.flatMap({ UUID(uuidString: $0.lastPathComponent) }),
                  Self.library?.delete(id) == true else {
                client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
                return
            }
            body = Data("{\"id\":\"\(id.uuidString)\",\"deleted\":true}".utf8)
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: statusCode, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func requestBody() throws -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { throw URLError(.cannotDecodeRawData) }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count == 0 { return data }
            guard count > 0 else { throw URLError(.cannotDecodeRawData) }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    override func stopLoading() {}
}

nonisolated private final class FixtureLibrary: @unchecked Sendable {
    private let lock = NSLock()
    private var recipes: [Recipe]
    private let lateIDs: Set<UUID>
    static let lateDraftID = UUID(uuidString: "00000000-0000-0000-0000-000000000006")!
    static let lateRecipeID = UUID(uuidString: "00000000-0000-0000-0000-000000000007")!
    private var latePageFailed = false

    init(recipes: [Recipe], lateDrafts: Bool = false, lateRecipes: Bool = false) {
        self.recipes = recipes
        lateIDs = Set((lateDrafts ? [Self.lateDraftID] : []) + (lateRecipes ? [Self.lateRecipeID] : []))
    }

    func all() -> [Recipe] {
        lock.withLock { recipes }
    }

    func library() -> [Recipe] {
        all().filter { !lateIDs.contains($0.id) }
    }

    func page(_ request: KitchenRequest) throws -> KitchenPage {
        let matches = all().filter { request.query.matches($0) }
        let early = matches.filter { !lateIDs.contains($0.id) }
        let late = matches.filter { lateIDs.contains($0.id) }
        let paged = !early.isEmpty && !late.isEmpty
        if paged, request.cursor != nil {
            let failFirst = lock.withLock { () -> Bool in
                defer { latePageFailed = true }
                return !latePageFailed
            }
            if failFirst { throw URLError(.notConnectedToInternet) }
        }
        let shown = paged ? (request.cursor == nil ? early : late) : matches
        let cursor: Any = paged && request.cursor == nil
            ? ["updated_at": "2026-01-01T00:00:00Z", "id": shown[shown.count - 1].id.uuidString] : NSNull()
        let body = try JSONSerialization.data(withJSONObject: [
            "recipes": try JSONSerialization.jsonObject(with: JSONEncoder().encode(shown)),
            "next_cursor": cursor,
        ])
        return try JSONDecoder().decode(KitchenPage.self, from: body)
    }

    func summary(folders: [Folder]) throws -> KitchenSummary {
        let published = all().filter { $0.status == .published }
        let counts: [[String: Any]] = folders.map { folder in
            ["id": folder.id.uuidString, "name": folder.name,
             "recipe_count": published.filter { $0.folderIDs.contains(folder.id) }.count]
        }
        let body = try JSONSerialization.data(withJSONObject: ["tags": [Any](), "folders": counts])
        return try JSONDecoder().decode(KitchenSummary.self, from: body)
    }

    func recipe(_ id: UUID) throws -> Recipe {
        guard let recipe = all().first(where: { $0.id == id }) else { throw URLError(.fileDoesNotExist) }
        return recipe
    }

    func setFolder(_ folder: UUID, for id: UUID, assigned: Bool) throws {
        try lock.withLock {
            guard let index = recipes.firstIndex(where: { $0.id == id }) else {
                throw URLError(.fileDoesNotExist)
            }
            recipes[index].folderIDs = FolderMembership.setting(folder, assigned: assigned, in: recipes[index].folderIDs)
        }
    }

    func update(_ id: UUID, with data: Data) throws -> Data {
        try lock.withLock {
            guard let index = recipes.firstIndex(where: { $0.id == id }),
                  let body = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  body["expected_version"] as? Int == recipes[index].version,
                  let tags = body["tags"] as? [String],
                  var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(recipes[index])) as? [String: Any]
            else { throw URLError(.cannotDecodeContentData) }
            let original = recipes[index]
            for field in ["title", "source_url", "source_name", "notes", "status"] {
                json[field] = body[field]
            }
            for field in ["ingredients", "instructions"] {
                guard let children = body[field] as? [[String: Any]] else { throw URLError(.cannotDecodeContentData) }
                json[field] = children.enumerated().map { position, child in
                    child.merging(["recipe_id": id.uuidString, "user_id": original.userID.uuidString,
                                   "position": position]) { _, value in value }
                }
            }
            json["tags"] = tags.map { ["name": $0] }
            json["version"] = original.version + 1
            let response = try JSONSerialization.data(withJSONObject: json)
            recipes[index] = try JSONDecoder().decode(Recipe.self, from: response)
            return response
        }
    }

    func delete(_ id: UUID) -> Bool {
        lock.withLock {
            guard let index = recipes.firstIndex(where: { $0.id == id }) else { return false }
            recipes.remove(at: index)
            return true
        }
    }
}
#endif
