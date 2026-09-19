//
//  UniTests.swift
//  UniTests
//
//  Created by Anlon Zhu on 9/11/26.
//

import Foundation
import ImageIO
import Supabase
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Uni

struct UniTests {

    @Test func includes_apple_nonce_in_supabase_credentials() {
        let nonce = "apple-nonce"

        let credentials = appleCredentials(idToken: "id-token", nonce: nonce)

        #expect(credentials.nonce == nonce)
    }

    @Test func hashes_apple_nonce_for_id_token() {
        #expect(
            appleIDTokenNonce("apple-nonce")
                == "18720d3fd6296cd04d1ee76981969261a6ca5f34af0ca82a912cd0b38d5d2e8a"
        )
    }

    @Test func formats_apple_name_for_metadata() {
        var components = PersonNameComponents()
        components.givenName = "Ada"
        components.familyName = "Lovelace"

        #expect(appleFullName(components) == "Ada Lovelace")
    }

    @Test func omits_missing_apple_name() {
        #expect(appleFullName(nil) == nil)
    }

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
    @Test func cancelled_refresh_preserves_loaded_library() async {
        var loadCount = 0
        var refreshContinuation: CheckedContinuation<([Recipe], [Folder]), Error>?
        let recipe = sampleRecipe()
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            loadLibrary: {
                loadCount += 1
                if loadCount == 1 {
                    return ([recipe], [])
                }
                return try await withCheckedThrowingContinuation {
                    refreshContinuation = $0
                }
            },
            sleep: { _ in }
        )

        await store.load()
        let refreshTask = Task { await store.load() }
        await Task.yield()

        #expect(store.recipes.map(\.id) == [recipe.id])
        guard case .loaded = store.loadState else {
            Issue.record("Expected the loaded state during refresh")
            return
        }

        refreshContinuation?.resume(throwing: CancellationError())
        await refreshTask.value

        guard case .loaded = store.loadState else {
            Issue.record("Expected the loaded state after cancellation")
            return
        }
    }

    @Test func retries_jwt_issued_at_future() async {
        var loadCount = 0
        let recipe = sampleRecipe()
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            loadLibrary: {
                loadCount += 1
                if loadCount == 1 {
                    throw PostgrestError(
                        code: "PGRST303",
                        message: "JWT issued at future"
                    )
                }
                return ([recipe], [])
            },
            sleep: { _ in }
        )

        await store.load()

        #expect(loadCount == 2)
        #expect(store.recipes.map(\.id) == [recipe.id])
        guard case .loaded = store.loadState else {
            Issue.record("Expected the loaded state after retry")
            return
        }
    }

    @Test func does_not_retry_other_postgrest_errors() async {
        var loadCount = 0
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            loadLibrary: {
                loadCount += 1
                throw PostgrestError(code: "42501", message: "permission denied")
            },
            sleep: { _ in }
        )

        await store.load()

        #expect(loadCount == 1)
        guard case .failed = store.loadState else {
            Issue.record("Expected a failed state for a non-transient error")
            return
        }
    }

    @Test func cover_path_uses_owner_and_recipe_ids() {
        let userID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let recipeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

        #expect(
            CoverUpload.path(userID: userID, recipeID: recipeID)
                == "00000000-0000-0000-0000-000000000002/"
                    + "00000000-0000-0000-0000-000000000001/cover.jpg"
        )
    }

    @Test func cover_path_matches_postgres_lowercase_uuid_text() {
        let userID = UUID(uuidString: "ABCDEF00-0000-0000-0000-00000000000A")!
        let recipeID = UUID(uuidString: "FEDCBA00-0000-0000-0000-00000000000B")!

        #expect(
            CoverUpload.path(userID: userID, recipeID: recipeID)
                == "abcdef00-0000-0000-0000-00000000000a/"
                    + "fedcba00-0000-0000-0000-00000000000b/cover.jpg"
        )
    }

    @Test func cover_accepts_ten_megabyte_image() throws {
        try CoverUpload.validate(
            byteCount: 10 * 1_024 * 1_024,
            contentTypes: [.jpeg]
        )
    }

    @Test func cover_rejects_image_over_ten_megabytes() {
        #expect(throws: CoverError.fileTooLarge) {
            try CoverUpload.validate(
                byteCount: 10 * 1_024 * 1_024 + 1,
                contentTypes: [.jpeg]
            )
        }
    }

    @Test func cover_rejects_non_image() {
        #expect(throws: CoverError.notImage) {
            try CoverUpload.validate(byteCount: 100, contentTypes: [.plainText])
        }
    }

    @Test func cover_rejects_malformed_image_data() {
        #expect(throws: CoverError.notImage) {
            try CoverUpload.prepare(data: Data("not an image".utf8), contentTypes: [.jpeg])
        }
    }

    @Test func cover_downscales_long_edge_to_2048_pixels() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 3_000, height: 1_500)).image {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 3_000, height: 1_500))
        }
        let source = try #require(image.jpegData(compressionQuality: 1))

        let prepared = try CoverUpload.prepare(data: source, contentTypes: [.jpeg])
        let imageSource = try #require(CGImageSourceCreateWithData(prepared as CFData, nil))
        let result = try #require(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))

        #expect(result.width == 2_048)
        #expect(result.height == 1_024)
    }

    @Test func unfiled_filter_includes_only_recipes_without_folders() {
        let folderID = UUID()
        var filed = sampleRecipe()
        filed.folderIDs = [folderID]
        let unfiled = sampleRecipe()

        #expect(LibraryRecipeFilter.unfiled.includes(unfiled))
        #expect(!LibraryRecipeFilter.unfiled.includes(filed))
    }

    @Test func folder_filter_includes_every_matching_membership() {
        let firstFolderID = UUID()
        let secondFolderID = UUID()
        var recipe = sampleRecipe()
        recipe.folderIDs = [firstFolderID, secondFolderID]

        #expect(LibraryRecipeFilter.folder(firstFolderID).includes(recipe))
        #expect(LibraryRecipeFilter.folder(secondFolderID).includes(recipe))
    }

    @Test func all_filter_includes_unfiled_recipe() {
        #expect(LibraryRecipeFilter.all.includes(sampleRecipe()))
    }

    @Test func duplicate_folder_name_has_readable_error() {
        let error = PostgrestError(code: "23505", message: "duplicate key")

        let wrapped = FolderError.wrapping(error)

        #expect(wrapped.localizedDescription == "You already have a folder with that name.")
    }

    @Test func decodes_embedded_folder_memberships() {
        let folderID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!

        let recipe = sampleRecipe(folderIDs: [folderID])

        #expect(recipe.folderIDs == [folderID])
    }

    @Test func encodes_membership_database_columns() throws {
        let recipeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let folderID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
        let userID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

        let data = try JSONEncoder().encode(
            RecipeFolderWrite(recipeID: recipeID, folderID: folderID, userID: userID)
        )
        let object = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: String]
        )

        #expect(object["recipe_id"] == recipeID.uuidString)
        #expect(object["folder_id"] == folderID.uuidString)
        #expect(object["user_id"] == userID.uuidString)
    }

    @Test func encodes_folder_owner_column() throws {
        let userID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

        let data = try JSONEncoder().encode(FolderWrite(userID: userID, name: "Weeknight"))
        let object = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: String]
        )

        #expect(object["user_id"] == userID.uuidString)
    }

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

    @Test func account_delete_uses_authenticated_endpoint() async throws {
        let client = apiClient(protocolClass: AccountDeleteURLProtocol.self)

        try await client.deleteAccount()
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

private final class AccountDeleteURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isExpectedRequest = request.httpMethod == "DELETE"
            && request.url?.path == "/v1/account"
            && request.value(forHTTPHeaderField: "Authorization") == "Bearer access-token"
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: isExpectedRequest ? 200 : 400,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        let body = Data(#"{"deleted":true}"#.utf8)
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

private func sampleRecipe(folderIDs: [UUID] = []) -> Recipe {
    let memberships = folderIDs
        .map { #"{"folder_id":"\#($0.uuidString)"}"# }
        .joined(separator: ",")
    return try! JSONDecoder().decode(
        Recipe.self,
        from: Data(
            #"{"id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","title":"Toast","source_url":null,"source_name":null,"notes":null,"cover_path":null,"status":"draft","version":1,"created_at":"2026-09-13T00:00:00Z","updated_at":"2026-09-13T00:00:00Z","ingredients":[],"instructions":[],"recipe_folders":[\#(memberships)]}"#.utf8
        )
    )
}
