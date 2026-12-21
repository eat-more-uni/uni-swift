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
        else { fatalError("Expected --pr-import-fixture cancel|success|library") }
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
    private(set) lazy var store: RecipeStore = {
        let seed = try! JSONDecoder().decode(Recipe.self, from: Data(#"""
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
        """#.utf8))
        var other = try! JSONDecoder().decode(Recipe.self, from: Data(#"""
        {"id":"00000000-0000-0000-0000-000000000003",
         "user_id":"00000000-0000-0000-0000-000000000002",
         "title":"Seeded toast", "status":"published", "version":1,
         "created_at":"2026-01-01T00:00:00Z", "updated_at":"2026-01-01T00:00:00Z"}
        """#.utf8))
        other.tags = ["Breakfast"]
        let seeds = PRFixtureURLProtocol.mode == .library ? [seed, other] : [seed]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PRFixtureURLProtocol.self]
        return RecipeStore(
            apiClient: APIClient(
                baseURL: URL(string: "https://fixture.invalid")!,
                session: URLSession(configuration: configuration),
                accessToken: { "fixture-token" }
            ),
            recipes: seeds,
            loadLibrary: { (seeds, []) },
            fetchRecipe: { id in
                guard let recipe = seeds.first(where: { $0.id == id }) else {
                    throw URLError(.fileDoesNotExist)
                }
                return recipe
            }
        )
    }()

    private init() {}
}

/// Answers `POST /v1/import` with a production-shaped body, or holds it open
/// until the app cancels. Every other request fails, so nothing can leak out.
/// - `success`: `Fixture noodles`, the draft the success journey edits.
/// - `cancel`: no answer, so the cancel journey can close an import in flight.
nonisolated final class PRFixtureURLProtocol: URLProtocol, @unchecked Sendable {
    enum Mode: String { case cancel, success, library }
    nonisolated(unsafe) static var mode = Mode.success

    private static let body = Data(#"""
    {"source_url":"https://fixture.invalid/recipe","source_name":"Synthetic fixture",
     "title":"Fixture noodles","ingredients":[{"text":"Synthetic noodles"}],
     "instructions":["Stir the synthetic noodles."],"warnings":[]}
    """#.utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body: Data
        switch (Self.mode, request.httpMethod, request.url?.path) {
        case (.cancel, "POST", "/v1/import"):
            return
        case (.success, "POST", "/v1/import"):
            body = Self.body
        case (.library, "DELETE", "/v1/recipes/00000000-0000-0000-0000-000000000001"):
            body = Data(#"{"id":"00000000-0000-0000-0000-000000000001","deleted":true}"#.utf8)
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif
