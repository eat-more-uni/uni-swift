import Foundation
import Testing
@testable import Uni

@MainActor
@Suite(.serialized)
struct RecipeStoreImportTests {
    private let store: RecipeStore

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImportURLProtocol.self]
        store = RecipeStore(apiClient: APIClient(
            baseURL: URL(string: "https://example.invalid")!,
            session: URLSession(configuration: configuration),
            accessToken: { "token" }
        ))
        ImportURLProtocol.response = (200, Data(#"""
        {"source_url":"https://example.com/soup","title":"Soup",
         "ingredients":["Carrots"],"instructions":["Simmer."]}
        """#.utf8))
        ImportURLProtocol.request = nil
    }

    @Test func importing_a_link_sends_it_and_returns_an_unsaved_recipe() async throws {
        let imported = try await store.importRecipe(from: "https://example.com/soup")
        let request = try #require(ImportURLProtocol.request)
        #expect(request.path == "/v1/import")
        #expect(request.body == ["url": "https://example.com/soup"])
        #expect(imported.title == "Soup")
        #expect(imported.ingredients.map(\.text) == ["Carrots"])
        #expect(store.recipes.isEmpty)
    }

    @Test func importing_text_sends_the_text_and_its_source() async throws {
        let imported = try await store.importRecipe(text: "Carrots. Simmer.", sourceURL: "https://example.com/soup")
        let request = try #require(ImportURLProtocol.request)
        #expect(request.path == "/v1/import/text")
        #expect(request.body == ["text": "Carrots. Simmer.", "source_url": "https://example.com/soup"])
        #expect(imported.instructions == ["Simmer."])
        #expect(store.recipes.isEmpty)
    }

    @Test func a_page_without_a_recipe_keeps_the_servers_reason() async {
        ImportURLProtocol.response = (422, Data(#"{"code":"no_recipe_found","message":"No recipe here."}"#.utf8))
        await #expect {
            try await store.importRecipe(from: "https://example.com/about")
        } throws: { error in
            guard case RecipeError.importFailed(let failure) = error else { return false }
            return failure.code == "no_recipe_found"
        }
        #expect(store.recipes.isEmpty)
    }
}

private final class ImportURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var response = (status: 200, body: Data())
    nonisolated(unsafe) static var request: (path: String, body: [String: String])?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.request = (request.url!.path, Self.body(of: request))
        let response = HTTPURLResponse(
            url: request.url!, statusCode: Self.response.status,
            httpVersion: nil, headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(of request: URLRequest) -> [String: String] {
        guard let stream = request.httpBodyStream else { return [:] }
        stream.open()
        defer { stream.close() }
        let object = try? JSONSerialization.jsonObject(with: stream)
        return object as? [String: String] ?? [:]
    }
}
