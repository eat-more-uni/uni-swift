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
        let recipe = sampleRecipe()
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ConflictURLProtocol.self),
            recipes: [recipe]
        )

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

    @Test func delete_conflict_preserves_recipe() async {
        let recipe = sampleRecipe()
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ConflictURLProtocol.self),
            recipes: [recipe]
        )

        do {
            try await store.delete(recipe)
            Issue.record("Expected a conflict")
        } catch RecipeError.conflict {
            #expect(store.recipes.map(\.id) == [recipe.id])
        } catch {
            Issue.record("Expected a conflict, got \(error)")
        }
    }

    @Test func confirmed_delete_removes_recipe() async {
        let recipe = sampleRecipe()
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            recipes: [recipe]
        )

        do {
            try await store.delete(recipe)
        } catch {
            Issue.record("Expected a confirmed delete, got \(error)")
            return
        }

        #expect(store.recipes.isEmpty)
    }

    @Test func delete_encodes_expected_version() throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase

        let data = try encoder.encode(RecipeDeleteRequest(expectedVersion: 7))

        #expect(String(decoding: data, as: UTF8.self) == #"{"expected_version":7}"#)
    }

    @Test func editor_preserves_typed_text_after_conflict() async {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ConflictURLProtocol.self),
            recipes: [sampleRecipe()]
        )
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())
        editor.title = "Locally edited toast"

        let saved = await editor.save(using: store, status: .draft)

        #expect(saved == false)
        #expect(editor.title == "Locally edited toast")
        #expect(editor.hasConflict)
    }

    @Test func editor_rejects_dashboard_change_without_version_bump() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())
        editor.title = "Locally edited toast"
        var dashboardRecipe = sampleRecipe()
        dashboardRecipe.title = "Dashboard toast"

        let current = editor.acceptsCurrentRecipe(dashboardRecipe)

        #expect(current == false)
        #expect(editor.title == "Locally edited toast")
        #expect(editor.hasConflict)
    }

    @Test func editor_marks_server_reported_missing_fields() async {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: IncompleteURLProtocol.self),
            recipes: [sampleRecipe()]
        )
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())

        let saved = await editor.save(using: store, status: .published)

        #expect(saved == false)
        #expect(editor.missingFields == ["instructions"])
        #expect(editor.hasConflict == false)
    }
}

private final class ConflictURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 409,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: conflictBody)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class IncompleteURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 422,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        let body = Data(
            #"{"code":"incomplete","message":"recipe is incomplete","missing":["instructions"]}"#.utf8
        )
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class DeleteSuccessURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        let body = Data(
            #"{"id":"00000000-0000-0000-0000-000000000001","deleted":true}"#.utf8
        )
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private let conflictBody = Data(
    #"{"code":"conflict","message":"recipe changed","correlation_id":"test"}"#.utf8
)

private func apiClient(protocolClass: AnyClass) -> APIClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [protocolClass]
    return APIClient(
        baseURL: URL(string: "https://example.com")!,
        session: URLSession(configuration: configuration),
        accessToken: { "access-token" }
    )
}

private func sampleRecipe() -> Recipe {
    try! JSONDecoder().decode(
        Recipe.self,
        from: Data(
            #"{"id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","title":"Toast","source_url":null,"source_name":null,"notes":null,"cover_path":null,"status":"draft","version":1,"created_at":"2026-09-13T00:00:00Z","updated_at":"2026-09-13T00:00:00Z","ingredients":[],"instructions":[]}"#.utf8
        )
    )
}
