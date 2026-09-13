//
//  UniTests.swift
//  UniTests
//
//  Created by Anlon Zhu on 9/11/26.
//

import Foundation
import Supabase
import Testing
@testable import Uni

struct UniTests {

    @Test func includes_google_nonce_in_supabase_credentials() {
        let nonce = "google-nonce"

        let credentials = googleCredentials(
            idToken: "id-token",
            accessToken: "access-token",
            nonce: nonce
        )

        #expect(credentials.nonce == nonce)
    }

    @Test func hashes_google_nonce_for_id_token() {
        #expect(
            googleIDTokenNonce("google-nonce")
                == "cc97994d514093b5ea5e59d14804b984df73f31a789cf6247883301a58c70b16"
        )
    }

}

@MainActor
struct RecipeStoreTests {
    @Test func decodes_incomplete_fields() {
        let data = Data(
            #"{"code":"incomplete","message":"recipe is incomplete","missing":["title","instructions"]}"#.utf8
        )

        guard case .incomplete(let missing) = RecipeError.response(
            statusCode: 422,
            data: data
        ) else {
            Issue.record("Expected an incomplete error")
            return
        }

        #expect(missing == ["title", "instructions"])
    }

    @Test func preserves_recipe_after_conflict() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ConflictURLProtocol.self]
        let client = APIClient(
            baseURL: URL(string: "https://example.com")!,
            session: URLSession(configuration: configuration),
            accessToken: { "access-token" }
        )
        let recipe = sampleRecipe()
        let store = RecipeStore(apiClient: client, recipes: [recipe])

        do {
            try await store.update(recipe)
            Issue.record("Expected a conflict")
        } catch RecipeError.conflict {
            #expect(store.recipes.map(\.title) == ["Toast"])
            #expect(store.recipes.map(\.version) == [1])
        } catch {
            Issue.record("Expected a conflict, got \(error)")
        }
    }
}

private final class ConflictURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let data = Data(
            #"{"code":"conflict","message":"recipe changed","correlation_id":"test"}"#.utf8
        )
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 409,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func sampleRecipe() -> Recipe {
    try! JSONDecoder().decode(
        Recipe.self,
        from: Data(
            #"{"id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","title":"Toast","source_url":null,"source_name":null,"notes":null,"cover_path":null,"status":"draft","version":1,"created_at":"2026-09-13T00:00:00Z","updated_at":"2026-09-13T00:00:00Z","ingredients":[],"instructions":[]}"#.utf8
        )
    )
}
