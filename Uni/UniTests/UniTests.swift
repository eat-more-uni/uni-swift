//
//  UniTests.swift
//  UniTests
//
//  Created by Anlon Zhu on 9/11/26.
//

import Foundation
import ImageIO
import Supabase
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Uni

private enum TestFailure: Error {
    case expected
}

struct UniTests {

    @Test func accepts_unexpired_stored_session() {
        #expect(isUsableSession(present: true, expired: false))
    }

    @Test func rejects_expired_stored_session() {
        #expect(!isUsableSession(present: true, expired: true))
    }

    @Test func rejects_missing_stored_session() {
        #expect(!isUsableSession(present: false, expired: false))
    }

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

struct GalleryLayoutTests {
    @Test func leaves_a_bezel_around_gallery_content() {
        #expect(GalleryLayoutMetrics.contentWidth(for: 393) == 377)
    }

    @Test func keeps_two_columns_on_narrow_phones() {
        #expect(GalleryLayoutMetrics.columnCount(for: 320) == 2)
    }

    @Test func adds_columns_on_wider_screens() {
        #expect(GalleryLayoutMetrics.columnCount(for: 768) == 4)
    }

    @Test func places_only_frames_available_during_subview_changes() {
        #expect(MasonryLayout.placementCount(frameCount: 2, subviewCount: 3) == 2)
    }
}

@MainActor
struct CoverPresentationTests {
    @Test func justifies_each_placeholder_line_to_available_width() {
        let layout = PlaceholderCoverTitleLayout(
            title: "Roast chicken with lemon garlic and herbs",
            width: 180
        )
        let fontWeight = UIFont.Weight.semibold
        let expectedWidth: CGFloat = 144

        for line in layout.lines {
            let font = UIFont.systemFont(ofSize: line.fontSize, weight: fontWeight)
            let width = (line.text as NSString).size(withAttributes: [.font: font]).width
            #expect(abs(width - expectedWidth) < 1)
        }
    }

    @Test func preserves_every_word_in_placeholder_title() {
        let title = "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen"
        let layout = PlaceholderCoverTitleLayout(
            title: title,
            width: 180
        )

        #expect(layout.lines.map(\.text).joined(separator: " ") == title)
    }

    @Test(arguments: [CGFloat(0), -10, 0.5, .nan, .infinity])
    func placeholder_layout_finishes_for_degenerate_width(width: CGFloat) {
        let layout = PlaceholderCoverTitleLayout(title: "Roast chicken", width: width)

        for line in layout.lines {
            #expect(line.fontSize.isFinite)
            #expect(line.fontSize >= 0)
        }
    }

    @Test func placeholder_layout_finishes_for_zero_height() {
        let layout = PlaceholderCoverTitleLayout(title: "Roast chicken", width: 180, height: 0)

        #expect(layout.lines.isEmpty)
    }

    @Test func fits_single_word_within_placeholder_height() {
        let layout = PlaceholderCoverTitleLayout(title: "I", width: 180)
        let lineHeight = UIFont.systemFont(
            ofSize: layout.lines[0].fontSize,
            weight: .semibold
        ).lineHeight

        #expect(lineHeight <= 144)
    }

    @Test func reuses_loaded_cover_for_same_request() async {
        let cache = CoverImageCache()
        let request = CoverImageRequest(path: "covers/recipe.jpg", refreshID: UUID())
        let image = UIImage()

        cache.insert(image, for: request)

        #expect(cache.image(for: request) === image)
        let loaded = await cache.load(request)
        #expect(loaded === image)
    }

    @Test func retained_cell_image_is_only_shown_for_its_loaded_request() {
        let request = CoverImageRequest(path: "covers/recipe.jpg", refreshID: UUID())
        let image = UIImage()
        let loaded = RecipeCoverImage.LoadedCover(request: request, image: image)
        #expect(loaded.image(for: request) === image)
        #expect(loaded.image(for: nil) == nil)
        #expect(loaded.image(for: CoverImageRequest(path: "other.jpg", refreshID: request.refreshID)) == nil)
        #expect(loaded.image(for: CoverImageRequest(path: request.path, refreshID: UUID())) == nil)
    }

    @Test func cold_and_refreshed_requests_do_not_reuse_another_cover() {
        let cache = CoverImageCache()
        let request = CoverImageRequest(path: "covers/recipe.jpg", refreshID: UUID())
        #expect(cache.image(for: request) == nil)
        cache.insert(UIImage(), for: request)

        let refreshed = CoverImageRequest(path: request.path, refreshID: UUID())
        let otherPath = CoverImageRequest(path: "covers/other.jpg", refreshID: request.refreshID)
        #expect(cache.image(for: refreshed) == nil)
        #expect(cache.image(for: otherPath) == nil)
        cache.clear()
        #expect(cache.image(for: request) == nil)
    }
}

@MainActor
struct RecipeStoreTests {
    @Test func unchanged_library_refresh_preserves_cover_identity() async {
        let recipe = sampleRecipe(coverPath: "cover.jpg")
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            loadLibrary: { ([recipe], []) }
        )
        await store.load()
        let first = store.coverRefreshID(for: recipe.id)
        await store.load()
        #expect(store.coverRefreshID(for: recipe.id) == first)
    }

    @Test func retries_timed_out_network_operation() async throws {
        var attempts = 0

        let result: String = try await NetworkRetry.run(delayNanoseconds: 0) {
            attempts += 1
            if attempts == 1 {
                throw URLError(.timedOut)
            }
            return "uploaded"
        }

        #expect(result == "uploaded")
        #expect(attempts == 2)
    }

    @Test func does_not_retry_non_network_failure() async {
        var attempts = 0

        do {
            let _: String = try await NetworkRetry.run(delayNanoseconds: 0) {
                attempts += 1
                throw TestFailure.expected
            }
            Issue.record("Expected operation to fail")
        } catch {
            #expect(error as? TestFailure == .expected)
        }

        #expect(attempts == 1)
    }

    @Test func stops_after_three_network_timeouts() async {
        var attempts = 0

        do {
            let _: String = try await NetworkRetry.run(delayNanoseconds: 0) {
                attempts += 1
                throw URLError(.timedOut)
            }
            Issue.record("Expected operation to fail")
        } catch {
            #expect((error as? URLError)?.code == .timedOut)
        }

        #expect(attempts == 3)
    }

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
        let userID = UUID(uuidString: "ABCDEF00-0000-0000-0000-000000000002")!
        let recipeID = UUID(uuidString: "FEDCBA00-0000-0000-0000-000000000001")!

        #expect(
            CoverUpload.path(userID: userID, recipeID: recipeID)
                == "abcdef00-0000-0000-0000-000000000002/"
                    + "fedcba00-0000-0000-0000-000000000001/cover.jpg"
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

        let feedPhoto = try CoverUpload.prepare(data: source, contentTypes: [.jpeg], maxPixels: 768)
        let feedSource = try #require(CGImageSourceCreateWithData(feedPhoto as CFData, nil))
        let feedImage = try #require(CGImageSourceCreateImageAtIndex(feedSource, 0, nil))
        #expect(feedImage.width == 768)
        #expect(feedImage.height == 384)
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

    @Test func has_no_recipe_details_before_first_fetch() {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            recipes: [sampleRecipe()]
        )

        #expect(store.cachedRecipe(id: sampleRecipe().id) == nil)
    }

    @Test func reuses_fetched_recipe_details() async throws {
        let detailed = sampleRecipe(ingredients: ["Bread"])
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            recipes: [sampleRecipe()],
            fetchRecipe: { _ in detailed }
        )

        _ = try await store.recipe(id: detailed.id)

        #expect(store.cachedRecipe(id: detailed.id)?.ingredients.map(\.text) == ["Bread"])
    }

    @Test func cached_recipe_shows_current_folders() async throws {
        let folderID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            recipes: [sampleRecipe()],
            loadLibrary: { ([sampleRecipe(folderIDs: [folderID])], []) },
            fetchRecipe: { _ in sampleRecipe(ingredients: ["Bread"]) }
        )
        _ = try await store.recipe(id: sampleRecipe().id)

        await store.load()

        #expect(store.cachedRecipe(id: sampleRecipe().id)?.folderIDs == [folderID])
    }

    @Test func filing_a_detail_only_recipe_updates_its_cached_folders() async throws {
        let folderID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
        var stale = sampleRecipe()
        stale.version = 1
        var newer = sampleRecipe(ingredients: ["Bread"])
        newer.version = 2
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            recipes: [stale],
            fetchRecipe: { _ in newer },
            writeFolderMembership: { _, _, _ in }
        )
        _ = try await store.recipe(id: newer.id)

        try await store.setFolder(folderID, for: newer.id, assigned: true)
        #expect(store.cachedRecipe(id: newer.id)?.folderIDs == [folderID])

        try await store.setFolder(folderID, for: newer.id, assigned: false)
        #expect(store.cachedRecipe(id: newer.id)?.folderIDs == [])
    }

    @Test func ignores_cached_details_from_an_older_version() async throws {
        var edited = sampleRecipe()
        edited.version = 2
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            recipes: [edited],
            fetchRecipe: { _ in sampleRecipe(ingredients: ["Bread"]) }
        )

        _ = try await store.recipe(id: edited.id)

        #expect(store.cachedRecipe(id: edited.id) == nil)
    }

    @Test func deleting_recipe_forgets_its_details() async throws {
        let recipe = sampleRecipe()
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self),
            recipes: [recipe],
            fetchRecipe: { _ in sampleRecipe(ingredients: ["Bread"]) }
        )
        _ = try await store.recipe(id: recipe.id)

        try await store.delete(recipe)

        #expect(store.cachedRecipe(id: recipe.id) == nil)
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

    @Test func editor_starts_with_the_saved_cover() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe(coverPath: "cover.jpg"))

        #expect(editor.showsSavedCover)
        #expect(!editor.isDirty)
    }

    @Test func removing_the_saved_cover_is_a_change() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe(coverPath: "cover.jpg"))

        editor.removeCover()

        #expect(!editor.showsSavedCover)
        #expect(editor.isDirty)
    }

    @Test func choosing_a_cover_replaces_the_saved_one() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe(coverPath: "cover.jpg"))

        editor.chooseCover(Data([1]))

        #expect(!editor.showsSavedCover)
        #expect(editor.pendingCoverData == Data([1]))
        #expect(editor.isDirty)
    }

    @Test func removing_a_chosen_cover_leaves_no_cover() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe(coverPath: "cover.jpg"))
        editor.chooseCover(Data([1]))

        editor.removeCover()

        #expect(editor.pendingCoverData == nil)
        #expect(!editor.showsSavedCover)
    }

    @Test func removing_a_cover_from_a_recipe_without_one_changes_nothing() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())

        editor.removeCover()

        #expect(!editor.isDirty)
    }

    @Test func editor_marks_server_reported_missing_fields() async {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: IncompleteURLProtocol.self),
            recipes: [sampleRecipe()]
        )
        let editor = RecipeEditorViewModel(recipe: sampleRecipe(ingredients: ["Bread"]))
        editor.instructions.append(.init())
        editor.instructions[0].text = "Toast the bread."
        #expect(editor.validate(status: .published))

        let saved = await editor.save(using: store, status: .published)

        #expect(saved == false)
        #expect(editor.missingFields == ["instructions"])
        #expect(editor.hasConflict == false)
    }

    @Test func editor_validates_edited_ingredient_and_instruction_text() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe(ingredients: ["Bread"]))
        editor.instructions.append(.init())
        editor.ingredients[0].text = "   "
        editor.instructions[0].text = ""

        #expect(!editor.validate(status: .published))
        #expect(editor.missingFields == ["ingredients", "instructions"])
        #expect(editor.validate(status: .draft))
    }

    @Test func import_prefills_editor_without_saving() async throws {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ImportSuccessURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://example.com/toast"

        await importer.start(using: store)

        let result = try #require(importer.result)
        let editor = RecipeEditorViewModel(draft: result.draft)
        #expect(editor.title == "Toast")
        #expect(editor.ingredients.map(\.text) == ["Bread", "Butter"])
        #expect(editor.ingredients.map(\.quantity) == ["2", "1"])
        #expect(editor.ingredients.map(\.unit) == ["slice", "tbsp"])
        #expect(store.recipes.isEmpty)
    }

    @Test func import_prepares_cover_without_saving() async throws {
        ImportedCoverURLProtocol.imageData = try #require(
            UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image {
                UIColor.red.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
            }.jpegData(compressionQuality: 1)
        )
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ImportedCoverURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://example.com/toast"

        await importer.start(using: store)

        #expect(importer.result?.title == "Toast")
        #expect(importer.coverData?.isEmpty == false)
        #expect(importer.coverWarning == nil)
        #expect(store.recipes.isEmpty)
    }

    @Test func cover_failure_keeps_imported_recipe() async {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: FailedCoverURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://example.com/toast"

        await importer.start(using: store)

        #expect(importer.result?.title == "Toast")
        #expect(importer.coverData == nil)
        #expect(importer.coverWarning == "Cover image")
    }

    @Test func imported_draft_preserves_extracted_text() {
        let result = ImportedRecipe(
            sourceURL: "https://example.com/toast",
            sourceName: "Example Kitchen",
            title: "Toast",
            ingredients: [
                ImportedIngredient(text: "Bread", quantity: "2", unit: "slice"),
                ImportedIngredient(text: "Butter", quantity: "1", unit: "tbsp"),
            ],
            instructions: ["Toast the bread."],
            imageURL: nil,
            warnings: []
        )

        let draft = result.draft

        #expect(draft.title == "Toast")
        #expect(draft.sourceURL == "https://example.com/toast")
        #expect(draft.sourceName == "Example Kitchen")
        #expect(draft.status == .draft)
        #expect(draft.ingredients.map(\.text) == ["Bread", "Butter"])
        #expect(draft.ingredients.map(\.quantity) == ["2", "1"])
        #expect(draft.ingredients.map(\.unit) == ["slice", "tbsp"])
        #expect(draft.instructions.map(\.text) == ["Toast the bread."])
    }

    @Test func import_decodes_missing_fields_as_empty() throws {
        let data = Data(
            #"{"source_url":"https://example.com/recipe","warnings":["missing_title","missing_ingredients","missing_instructions"]}"#.utf8
        )

        let result = try JSONDecoder().decode(ImportedRecipe.self, from: data)

        #expect(result.title == nil)
        #expect(result.ingredients.isEmpty)
        #expect(result.instructions.isEmpty)
    }

    @Test func cancel_import_leaves_no_draft() async {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: SlowImportURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://example.com/toast"
        let task = Task { await importer.start(using: store) }
        await Task.yield()

        task.cancel()
        importer.cancel()
        await task.value

        #expect(importer.result == nil)
        #expect(!importer.isImporting)
        #expect(store.recipes.isEmpty)
    }

    @Test func retries_only_transient_import_failures() {
        #expect(ImportFailure(code: "fetch_failed", message: "failed").isRetryable)
        #expect(ImportFailure(code: "timeout", message: "timed out").isRetryable)
        #expect(ImportFailure(code: "upstream_error", message: "failed").isRetryable)
        #expect(!ImportFailure(code: "invalid_url", message: "invalid").isRetryable)
        #expect(!ImportFailure(code: "no_recipe_found", message: "missing").isRetryable)
    }

    @Test func reel_import_without_server_cover_warns_when_no_local_cover() async {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ImportAndSaveURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://www.instagram.com/reel/abc123/"
        await importer.start(using: store, reelCover: { _ in .none })

        #expect(importer.result != nil)
        #expect(importer.coverData == nil)
        #expect(importer.coverWarning == "Cover image")
    }

    @Test func reel_import_adds_local_cover_after_the_caption_is_pasted() async throws {
        let cover = try #require(
            UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image {
                UIColor.red.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
            }.jpegData(compressionQuality: 1)
        )
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: SocialCaptionRequiredURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://www.instagram.com/reel/abc123/"
        let localCover: @Sendable (URL) async -> ReelLocalCover = { _ in
            ReelLocalCover(thumbnail: cover, frame: nil)
        }
        await importer.start(using: store, reelCover: localCover)

        #expect(importer.isSocialCaption)
        #expect(importer.result == nil)

        importer.text = "Toast. Bread and butter."
        await importer.start(using: store, reelCover: localCover)

        #expect(importer.result != nil)
        #expect(importer.coverData != nil)
        #expect(importer.coverWarning == nil)
    }

    @Test func reel_import_asks_for_local_cover_only_for_reel_links() async {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ImportAndSaveURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://example.com/toast"
        await importer.start(using: store, reelCover: { _ in
            Issue.record("Non-reel links must not fetch a reel cover")
            return .none
        })

        #expect(importer.coverWarning == nil)
    }

    @Test func recognizes_instagram_reel_links() throws {
        #expect(ReelLocalCover.isReelLink(try #require(URL(string: "https://www.instagram.com/reel/abc/"))))
        #expect(!ReelLocalCover.isReelLink(try #require(URL(string: "http://www.instagram.com/reel/abc/"))))
        #expect(!ReelLocalCover.isReelLink(try #require(URL(string: "https://example.com/reel/abc/"))))
        #expect(!ReelLocalCover.isReelLink(try #require(URL(string: "https://www.instagram.com/p/abc/"))))
    }

    @Test func imported_editor_save_posts_draft() async throws {
        ImportAndSaveURLProtocol.recipeRequestBody = nil
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ImportAndSaveURLProtocol.self)
        )
        let importer = RecipeImportViewModel()
        importer.url = "https://example.com/toast"
        await importer.start(using: store)
        let result = try #require(importer.result)
        let editor = RecipeEditorViewModel(draft: result.draft)
        editor.title = "Edited Toast"
        editor.addTag("Make ahead")

        let saved = await editor.save(using: store, status: .draft)

        #expect(saved)
        #expect(store.recipes.count == 1)
        let data = try #require(ImportAndSaveURLProtocol.recipeRequestBody)
        let body = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(body["status"] as? String == "draft")
        #expect(body["title"] as? String == "Edited Toast")
        #expect(body["tags"] as? [String] == ["Make ahead"])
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

private class ImportSuccessURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        respond(with: importBody)
    }

    func respond(with body: Data) {
        let response = HTTPURLResponse(
            url: request.url!,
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

private final class ImportAndSaveURLProtocol: ImportSuccessURLProtocol, @unchecked Sendable {
    static var recipeRequestBody: Data?

    override func startLoading() {
        if request.url?.path == "/v1/recipes" {
            Self.recipeRequestBody = bodyData(from: request)
            respond(with: savedRecipeBody)
        } else {
            respond(with: importBody)
        }
    }
}

private final class SocialCaptionRequiredURLProtocol: ImportSuccessURLProtocol, @unchecked Sendable {
    override func startLoading() {
        guard request.url?.path == "/v1/import" else {
            respond(with: importBody)
            return
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 422,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(
            self,
            didLoad: Data(#"{"code":"social_caption_required","message":"Paste the caption."}"#.utf8)
        )
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class ImportedCoverURLProtocol: ImportSuccessURLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var imageData = Data()

    override func startLoading() {
        if request.url?.path == "/v1/import/image" {
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "image/jpeg"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.imageData)
            client?.urlProtocolDidFinishLoading(self)
        } else {
            respond(with: importedCoverBody)
        }
    }
}

private final class FailedCoverURLProtocol: ImportSuccessURLProtocol, @unchecked Sendable {
    override func startLoading() {
        if request.url?.path == "/v1/import/image" {
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 502,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(
                self,
                didLoad: Data(#"{"code":"fetch_failed","message":"could not fetch cover"}"#.utf8)
            )
            client?.urlProtocolDidFinishLoading(self)
        } else {
            respond(with: importedCoverBody)
        }
    }
}

private final class SlowImportURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}

private func bodyData(from request: URLRequest) -> Data? {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else { return nil }

    stream.open()
    defer { stream.close() }
    var data = Data()
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1_024)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let count = stream.read(buffer, maxLength: 1_024)
        guard count >= 0 else { return nil }
        if count == 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

private let conflictBody = Data(
    #"{"code":"conflict","message":"recipe changed","correlation_id":"test"}"#.utf8
)

private let importBody = Data(
    #"{"source_url":"https://example.com/toast","source_name":"Example Kitchen","title":"Toast","ingredients":[{"text":"Bread","quantity":"2","unit":"slice"},{"text":"Butter","quantity":"1","unit":"tbsp"}],"instructions":["Toast the bread."],"warnings":[]}"#.utf8
)

private let importedCoverBody = Data(
    #"{"source_url":"https://example.com/toast","source_name":"Example Kitchen","title":"Toast","ingredients":[{"text":"Bread","quantity":"2","unit":"slice"},{"text":"Butter","quantity":"1","unit":"tbsp"}],"instructions":["Toast the bread."],"image_url":"https://example.com/cover.jpg","warnings":[]}"#.utf8
)

private let savedRecipeBody = Data(
    #"{"id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","title":"Toast","source_url":"https://example.com/toast","source_name":"Example Kitchen","notes":null,"cover_path":null,"status":"draft","version":1,"created_at":"2026-09-18T00:00:00Z","updated_at":"2026-09-18T00:00:00Z","ingredients":[],"instructions":[]}"#.utf8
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

private func sampleRecipe(
    id: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
    coverPath: String? = nil,
    folderIDs: [UUID] = [],
    ingredients: [String] = [],
    tags: [String] = []
) -> Recipe {
    let cover = coverPath.map { #""\#($0)""# } ?? "null"
    let memberships = folderIDs
        .map { #"{"folder_id":"\#($0.uuidString)"}"# }
        .joined(separator: ",")
    let ingredientRows = ingredients.enumerated()
        .map { #"{"id":"\#(UUID().uuidString)","recipe_id":"\#(id.uuidString)","user_id":"00000000-0000-0000-0000-000000000002","position":\#($0.offset),"text":"\#($0.element)"}"# }
        .joined(separator: ",")
    let recipeTags = tags
        .map { #"{"name":"\#($0)"}"# }
        .joined(separator: ",")
    return try! JSONDecoder().decode(
        Recipe.self,
        from: Data(
            #"{"id":"\#(id.uuidString)","user_id":"00000000-0000-0000-0000-000000000002","title":"Toast","source_url":null,"source_name":null,"notes":null,"cover_path":\#(cover),"status":"draft","version":1,"created_at":"2026-09-13T00:00:00Z","updated_at":"2026-09-13T00:00:00Z","ingredients":[\#(ingredientRows)],"instructions":[],"recipe_folders":[\#(memberships)],"tags":[\#(recipeTags)]}"#.utf8
        )
    )
}

@MainActor
struct DockOverrideTests {
    @Test func dock_shows_when_nothing_hides_it() {
        #expect(!UniDockOverride().isHidden)
    }

    @Test func dock_hides_while_a_screen_asks() {
        let dock = UniDockOverride()

        dock.hide(for: "recipe")

        #expect(dock.isHidden)
    }

    @Test func dock_stays_hidden_until_every_screen_lets_go() {
        let dock = UniDockOverride()
        dock.hide(for: "recipe")
        dock.hide(for: "editor")

        dock.show(for: "recipe")

        #expect(dock.isHidden)
    }

    @Test func dock_returns_when_the_last_screen_lets_go() {
        let dock = UniDockOverride()
        dock.hide(for: "recipe")
        dock.hide(for: "editor")

        dock.show(for: "editor")
        dock.show(for: "recipe")

        #expect(!dock.isHidden)
    }
}

@MainActor
struct DockScrollStateTests {
    @Test func scrolling_down_shrinks_in_proportion_to_distance() {
        let dock = DockScrollState()
        dock.scrolled(to: 100, from: "list")
        dock.scrolled(to: 140, from: "list")
        #expect(dock.compactness == 0.5)
    }

    @Test func scrolling_up_grows_back() {
        let dock = DockScrollState()
        dock.scrolled(to: 100, from: "list")
        dock.scrolled(to: 180, from: "list")
        dock.scrolled(to: 140, from: "list")
        #expect(dock.compactness == 0.5)
    }

    @Test func long_scroll_stops_at_fully_shrunk() {
        let dock = DockScrollState()
        dock.scrolled(to: 100, from: "list")
        dock.scrolled(to: 1_000, from: "list")
        #expect(dock.compactness == 1)
    }

    @Test func reaching_the_top_restores_full_size() {
        let dock = DockScrollState()
        dock.scrolled(to: 100, from: "list")
        dock.scrolled(to: 200, from: "list")
        dock.scrolled(to: 0, from: "list")
        #expect(dock.compactness == 0)
    }

    @Test func top_overscroll_does_not_count_toward_shrinking() {
        let dock = DockScrollState()
        dock.scrolled(to: -40, from: "list")
        dock.scrolled(to: 20, from: "list")
        #expect(dock.compactness == 0.25)
    }

    @Test func first_offset_does_not_shrink() {
        let dock = DockScrollState()
        dock.scrolled(to: 500, from: "list")
        #expect(dock.compactness == 0)
    }

    @Test func reset_restores_full_size() {
        let dock = DockScrollState()
        dock.scrolled(to: 100, from: "list")
        dock.scrolled(to: 200, from: "list")
        dock.reset()
        #expect(dock.compactness == 0)
    }

    @Test func moving_to_another_page_does_not_jump() {
        let dock = DockScrollState()
        dock.scrolled(to: 0, from: "kitchen")
        dock.scrolled(to: 40, from: "kitchen")
        dock.scrolled(to: 400, from: "detail")
        #expect(dock.compactness == 0.5)
    }

    @Test func a_new_page_scrolls_from_its_own_offset() {
        let dock = DockScrollState()
        dock.scrolled(to: 0, from: "kitchen")
        dock.scrolled(to: 400, from: "detail")
        dock.scrolled(to: 440, from: "detail")
        #expect(dock.compactness == 0.5)
    }
}

private func sampleFolder(
    id: UUID = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
    name: String = "Weeknights"
) -> Folder {
    try! JSONDecoder().decode(
        Folder.self,
        from: Data(
            #"{"id":"\#(id.uuidString)","user_id":"00000000-0000-0000-0000-000000000002","name":"\#(name)","created_at":"2026-09-13T00:00:00Z"}"#.utf8
        )
    )
}

struct FolderPreviewTests {
    @Test func mosaic_order_is_stable_across_library_reordering() {
        let folder = sampleFolder()
        let recipes = (1...4).map { index in
            var recipe = sampleRecipe(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(index)")!,
                coverPath: "\(index).jpg",
                folderIDs: [folder.id]
            )
            recipe.status = .published
            return recipe
        }
        #expect(FolderPreview.coverPaths(of: folder, in: recipes) == ["1.jpg", "2.jpg", "3.jpg"])
        #expect(FolderPreview.coverPaths(of: folder, in: Array(recipes.reversed())) == ["1.jpg", "2.jpg", "3.jpg"])
        var newest = recipes[3]
        newest.updatedAt = "2026-10-01T00:00:00Z"
        #expect(FolderPreview.coverPaths(of: folder, in: [recipes[0], newest]) == ["4.jpg", "1.jpg"])
    }

    @Test func shared_cover_paths_keep_the_member_recipe_identity() {
        let folder = sampleFolder()
        var outside = sampleRecipe(id: UUID(), coverPath: "shared.jpg")
        outside.status = .published
        var member = sampleRecipe(id: UUID(), coverPath: "shared.jpg", folderIDs: [folder.id])
        member.status = .published
        #expect(FolderPreview.coverRecipes(of: folder, in: [outside, member]).map(\.id) == [member.id])
    }

    @Test func saved_folder_uses_memberships() {
        let folder = sampleFolder(name: "Saved")
        var saved = sampleRecipe(id: UUID(), folderIDs: [folder.id])
        saved.status = .published
        let unsaved = sampleRecipe(id: UUID())

        #expect(FolderPreview.members(of: folder, in: [saved, unsaved]).map(\.id) == [saved.id])
    }

    @Test func only_saved_folder_is_permanent() {
        #expect(sampleFolder(name: "saved").isPermanent)
        #expect(!sampleFolder(name: "DRAFT").isPermanent)
        #expect(!sampleFolder(name: "Weeknights").isPermanent)
    }

    @Test func saved_folder_sorts_after_user_folders() {
        let folders = [
            sampleFolder(id: UUID(), name: "Weeknights"),
            sampleFolder(id: UUID(), name: "Saved"),
            sampleFolder(id: UUID(), name: "Baking")
        ]

        #expect(FolderOrdering.sorted(folders).map(\.name) == ["Baking", "Weeknights", "Saved"])
    }

    @Test func legacy_draft_folder_is_hidden() {
        let folders = [
            sampleFolder(id: UUID(), name: "Draft"),
            sampleFolder(id: UUID(), name: "Saved")
        ]

        #expect(FolderOrdering.visible(folders).map(\.name) == ["Saved"])
    }

    @Test func tile_shows_covers_of_member_recipes_only() {
        let folder = sampleFolder()
        var inside = sampleRecipe(id: UUID(), coverPath: "inside.jpg", folderIDs: [folder.id])
        inside.status = .published
        let recipes = [
            inside,
            sampleRecipe(id: UUID(), coverPath: "outside.jpg")
        ]
        #expect(FolderPreview.coverPaths(of: folder, in: recipes) == ["inside.jpg"])
    }

    @Test func tile_shows_at_most_three_covers() {
        let folder = sampleFolder()
        let recipes = (0..<6).map { index in
            var recipe = sampleRecipe(id: UUID(), coverPath: "\(index).jpg", folderIDs: [folder.id])
            recipe.status = .published
            return recipe
        }
        #expect(FolderPreview.coverPaths(of: folder, in: recipes).count == 3)
    }

    @Test func members_without_a_cover_are_skipped() {
        let folder = sampleFolder()
        var withoutCover = sampleRecipe(id: UUID(), folderIDs: [folder.id])
        withoutCover.status = .published
        var withCover = sampleRecipe(id: UUID(), coverPath: "one.jpg", folderIDs: [folder.id])
        withCover.status = .published
        let recipes = [
            withoutCover,
            withCover
        ]
        #expect(FolderPreview.coverPaths(of: folder, in: recipes) == ["one.jpg"])
    }

    @Test func an_empty_folder_has_no_covers() {
        #expect(FolderPreview.coverPaths(of: sampleFolder(), in: []).isEmpty)
    }

    @Test func counts_only_its_own_members() {
        let folder = sampleFolder()
        let recipes = (0..<3).map { index in
            var recipe = sampleRecipe(
                id: UUID(),
                folderIDs: index < 2 ? [folder.id] : []
            )
            recipe.status = .published
            return recipe
        }
        #expect(FolderPreview.memberCount(of: folder, in: recipes) == 2)
    }

    @Test func draft_members_are_hidden_from_folders() {
        let folder = sampleFolder()
        let draft = sampleRecipe(id: UUID(), folderIDs: [folder.id])

        #expect(FolderPreview.members(of: folder, in: [draft]).isEmpty)
    }

    @Test func dropping_a_recipe_already_in_the_folder_files_nothing() {
        let folder = sampleFolder()
        let filed = sampleRecipe(id: UUID(), folderIDs: [folder.id])
        let filing = FolderPreview.recipesToFile(
            ids: [filed.id.uuidString],
            from: [filed],
            into: folder
        )
        #expect(filing.isEmpty)
    }

    @Test func dropping_a_mixed_batch_files_only_the_unfiled_ones() {
        let folder = sampleFolder()
        var filed = sampleRecipe(id: UUID(), folderIDs: [folder.id])
        filed.status = .published
        var unfiled = sampleRecipe(id: UUID())
        unfiled.status = .published
        let filing = FolderPreview.recipesToFile(
            ids: [filed.id.uuidString, unfiled.id.uuidString],
            from: [filed, unfiled],
            into: folder
        )
        #expect(filing.map(\.id) == [unfiled.id])
    }

    @Test func dropped_text_that_is_not_one_of_your_recipes_files_nothing() {
        let folder = sampleFolder()
        let filing = FolderPreview.recipesToFile(
            ids: ["https://example.com", UUID().uuidString],
            from: [sampleRecipe(id: UUID())],
            into: folder
        )
        #expect(filing.isEmpty)
    }
}

struct SelectionStateTests {
    @Test func select_all_picks_every_item() {
        var selection = SelectionState<Int>(isActive: true)
        selection.toggleAll(of: [1, 2, 3])
        #expect(selection.selected == [1, 2, 3])
    }

    @Test func select_all_when_everything_is_picked_clears() {
        var selection = SelectionState<Int>(isActive: true, selected: [1, 2])
        selection.toggleAll(of: [1, 2])
        #expect(selection.selected.isEmpty)
    }

    @Test func select_all_of_nothing_picks_nothing() {
        var selection = SelectionState<Int>(isActive: true)
        selection.toggleAll(of: [])
        #expect(selection.selected.isEmpty)
    }

    @Test func leaving_clears_the_selection() {
        var selection = SelectionState<Int>(isActive: true, selected: [1])
        selection.exit()
        #expect(!selection.isActive && selection.selected.isEmpty)
    }

    @Test func items_that_leave_the_page_are_unpicked() {
        var selection = SelectionState<Int>(isActive: true, selected: [1, 2, 3])
        selection.keepOnly([2, 4])
        #expect(selection.selected == [2])
    }

    @Test func select_all_title_flips_once_everything_is_picked() {
        let selection = SelectionState<Int>(isActive: true, selected: [1, 2])
        #expect(selection.selectAllTitle(for: [1, 2]) == "Deselect All")
        #expect(selection.selectAllTitle(for: [1, 2, 3]) == "Select All")
        #expect(selection.selectAllTitle(for: []) == "Select All")
    }

    @Test func summary_counts_what_is_picked() {
        #expect(SelectionState<Int>(isActive: true).summary(noun: "recipes") == "Select recipes")
        #expect(SelectionState<Int>(isActive: true, selected: [1, 2]).summary(noun: "recipes") == "2 selected")
    }
}

struct ProfilePhotoTests {
    @Test func uses_the_avatar_url() {
        #expect(ProfilePhoto.url(avatarURL: "https://a.test/me.jpg", picture: "https://b.test/me.jpg")
            == URL(string: "https://a.test/me.jpg"))
    }

    @Test func falls_back_to_the_picture() {
        #expect(ProfilePhoto.url(avatarURL: nil, picture: "https://b.test/me.jpg")
            == URL(string: "https://b.test/me.jpg"))
    }

    @Test func has_no_photo_without_either() {
        #expect(ProfilePhoto.url(avatarURL: nil, picture: nil) == nil)
    }

    @Test func ignores_an_empty_avatar_url() {
        #expect(ProfilePhoto.url(avatarURL: "", picture: nil) == nil)
    }
}

struct RecipeSourceHostTests {
    @Test func source_host_drops_www() {
        var recipe = sampleRecipe()
        recipe.sourceURL = "https://www.thewoksoflife.com/mapo-tofu"
        #expect(recipe.sourceHost == "thewoksoflife.com")
    }

    @Test func recipe_without_a_source_has_no_host() {
        #expect(sampleRecipe().sourceHost == nil)
    }

    @Test func malformed_source_has_no_host() {
        var recipe = sampleRecipe()
        recipe.sourceURL = "not a url"
        #expect(recipe.sourceHost == nil)
    }
}

struct FolderMoveTests {
    private let source = sampleFolder(id: UUID(), name: "Weeknights")
    private let destination = sampleFolder(id: UUID(), name: "Saved")

    @Test func move_adds_to_the_destination_and_leaves_the_source() {
        let recipe = sampleRecipe(id: UUID(), folderIDs: [source.id])

        let steps = FolderMove.steps(moving: [recipe], from: source, to: destination)

        #expect(steps == [
            .init(recipeID: recipe.id, folderID: destination.id, assigned: true),
            .init(recipeID: recipe.id, folderID: source.id, assigned: false),
        ])
    }

    @Test func move_skips_adding_a_recipe_already_in_the_destination() {
        let recipe = sampleRecipe(id: UUID(), folderIDs: [source.id, destination.id])

        let steps = FolderMove.steps(moving: [recipe], from: source, to: destination)

        #expect(steps == [.init(recipeID: recipe.id, folderID: source.id, assigned: false)])
    }

    @Test func move_of_nothing_has_no_steps() {
        #expect(FolderMove.steps(moving: [], from: source, to: destination).isEmpty)
    }

    @Test func add_files_into_the_destination_and_keeps_the_source() {
        let recipe = sampleRecipe(id: UUID(), folderIDs: [source.id])

        let steps = FolderMove.steps(adding: [recipe], to: destination)

        #expect(steps == [.init(recipeID: recipe.id, folderID: destination.id, assigned: true)])
    }

    @Test func add_skips_a_recipe_already_in_the_destination() {
        let recipe = sampleRecipe(id: UUID(), folderIDs: [source.id, destination.id])

        #expect(FolderMove.steps(adding: [recipe], to: destination).isEmpty)
    }
}

@MainActor
struct RecipeEditorDirtyTests {
    @Test func an_untouched_recipe_is_not_dirty() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())
        #expect(editor.isDirty == false)
    }

    @Test func typing_a_title_makes_it_dirty() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())
        editor.title = "Sourdough"
        #expect(editor.isDirty)
    }

    @Test func restoring_the_original_title_is_not_dirty() {
        let recipe = sampleRecipe()
        let editor = RecipeEditorViewModel(recipe: recipe)
        editor.title = "Sourdough"
        editor.title = recipe.title
        #expect(editor.isDirty == false)
    }

    @Test func an_empty_new_recipe_is_not_dirty() {
        #expect(RecipeEditorViewModel().isDirty == false)
    }

    @Test func typing_into_a_new_recipe_makes_it_dirty() {
        let editor = RecipeEditorViewModel()
        editor.notes = "Rest overnight"
        #expect(editor.isDirty)
    }

    @Test func whitespace_alone_is_not_a_change() {
        let editor = RecipeEditorViewModel()
        editor.notes = "   "
        #expect(editor.isDirty == false)
    }

    // Tapping Add ingredient and leaving asks before discarding: the row
    // is empty, but the cook did something.
    @Test func adding_an_empty_ingredient_row_counts_as_a_change() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())
        editor.ingredients.append(.init())
        #expect(editor.isDirty)
    }

    @Test func filling_in_an_ingredient_makes_it_dirty() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())
        editor.ingredients.append(.init())
        editor.ingredients[0].text = "Gochujang"
        #expect(editor.isDirty)
    }

    @Test func adding_an_instruction_makes_it_dirty() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())
        editor.instructions.append(.init())
        editor.instructions[0].text = "Heat the pan"
        #expect(editor.isDirty)
    }

    @Test func adding_a_tag_makes_it_dirty() {
        let editor = RecipeEditorViewModel(recipe: sampleRecipe())

        editor.addTag("Make ahead")

        #expect(editor.isDirty)
    }

    @Test func adding_the_same_tag_twice_keeps_one() {
        let editor = RecipeEditorViewModel()

        editor.addTag("Spicy")
        editor.addTag("spicy")

        #expect(editor.tags == ["Spicy"])
    }

    @Test func suggestions_use_tags_from_other_recipes() {
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ImportSuccessURLProtocol.self),
            recipes: [
                sampleRecipe(id: UUID(), tags: ["Make ahead"]),
                sampleRecipe(id: UUID(), tags: ["Weeknight", "Spicy"]),
            ]
        )

        let suggestions = store.tagSuggestions(matching: "ma", excluding: [])

        #expect(suggestions == ["Make ahead"])
    }

    @Test func top_tags_rank_frequency_then_recency() {
        var recent = sampleRecipe(id: UUID(), tags: ["Weeknight", "Spicy"])
        recent.status = .published
        var older = sampleRecipe(id: UUID(), tags: ["spicy", "Quick"])
        older.status = .published
        let draft = sampleRecipe(id: UUID(), tags: ["Draft only"])
        let store = RecipeStore(
            apiClient: apiClient(protocolClass: ImportSuccessURLProtocol.self),
            recipes: [recent, older, draft]
        )

        #expect(store.topTags(limit: 2) == ["Spicy", "Weeknight"])
    }
}

struct RecipeMethodPageTests {
    @Test func swiping_left_turns_to_instructions() {
        #expect(RecipeMethodPage.ingredients.turned(by: CGSize(width: -80, height: 10)) == .instructions)
    }

    @Test func swiping_right_turns_back_to_ingredients() {
        #expect(RecipeMethodPage.instructions.turned(by: CGSize(width: 80, height: -10)) == .ingredients)
    }

    @Test func short_swipe_does_not_turn() {
        #expect(RecipeMethodPage.ingredients.turned(by: CGSize(width: -30, height: 0)) == nil)
    }

    @Test func mostly_vertical_drag_does_not_turn() {
        #expect(RecipeMethodPage.ingredients.turned(by: CGSize(width: -80, height: 90)) == nil)
    }

    @Test func swiping_past_the_last_page_does_not_turn() {
        #expect(RecipeMethodPage.instructions.turned(by: CGSize(width: -80, height: 0)) == nil)
    }
}

struct KitchenSearchTests {
    @Test func recipe_search_trims_query_and_explains_one_match() {
        var titleMatch = sampleRecipe(id: UUID(), tags: ["Gochujang"])
        titleMatch.title = "Gochujang noodles"
        titleMatch.status = .published
        var ingredientMatch = sampleRecipe(id: UUID(), ingredients: ["2 tbsp gochujang"])
        ingredientMatch.title = "Rice bowl"
        ingredientMatch.status = .published

        let results = KitchenSearch.recipes(
            matching: "  GOCHUJANG ",
            in: [titleMatch, ingredientMatch]
        )

        #expect(results.map(\.reason) == ["Title match", "Ingredient · 2 tbsp gochujang"])
    }

    @Test func recipe_search_matches_stored_tag_spelling() {
        var recipe = sampleRecipe(tags: ["Spicy"])
        recipe.status = .published

        let results = KitchenSearch.recipes(matching: "spicy", in: [recipe])

        #expect(results.map(\.reason) == ["Tag · Spicy"])
    }

    @Test func selected_tags_filter_while_text_keeps_searching() {
        var match = sampleRecipe(id: UUID(), ingredients: ["Gochujang"], tags: ["Spicy"])
        match.status = .published
        var wrongTag = sampleRecipe(id: UUID(), ingredients: ["Gochujang"], tags: ["Mild"])
        wrongTag.status = .published

        let results = KitchenSearch.recipes(
            matching: "gochujang",
            tags: ["spicy"],
            in: [match, wrongTag]
        )

        #expect(results.map(\.recipe.id) == [match.id])
        #expect(results.map(\.reason) == ["Ingredient · Gochujang"])
    }

    @Test func selected_tag_alone_returns_tagged_recipes() {
        var recipe = sampleRecipe(tags: ["Spicy"])
        recipe.status = .published

        let results = KitchenSearch.recipes(matching: "", tags: ["Spicy"], in: [recipe])

        #expect(results.map(\.reason) == ["Tag · Spicy"])
    }
}

@MainActor
struct RecipeCoverLayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 402, height: 874)

    /// The cover's frame when the page content is held to one screen's
    /// height, as the recipe zoom holds its copy of the page.
    private func coverFrame(ingredients: Int) -> CGRect? {
        let recipe = sampleRecipe(ingredients: (1...ingredients).map { "ingredient \($0)" })
        let coordinator = CoverZoomCoordinator()
        let view = RecipeDetailContent(
            recipe: recipe,
            store: RecipeStore(apiClient: apiClient(protocolClass: DeleteSuccessURLProtocol.self)),
            showsDetails: true,
            methodPage: .constant(.ingredients),
            reportsLayout: true
        )
        .frame(width: screen.width, height: screen.height, alignment: .top)
        .coordinateSpace(.named(RecipeDetailContent.space))
        .environment(coordinator)

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: screen)
        window.frame = screen
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        defer { window.isHidden = true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return coordinator.detailLayout(for: recipe.id)?.hero
    }

    @Test func long_recipe_keeps_its_cover_full_size() throws {
        let short = try #require(coverFrame(ingredients: 1))
        let long = try #require(coverFrame(ingredients: 40))

        #expect(long.height == short.height, "long recipe cover \(long.height)pt, short \(short.height)pt")
    }
}

private let flourID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!
private let saltID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F2")!
private let mixID = UUID(uuidString: "00000000-0000-0000-0000-0000000000E1")!

/// Bread with flour and salt and one step, every child under a fixed ID.
private func breadRecipe() -> Recipe {
    try! JSONDecoder().decode(
        Recipe.self,
        from: Data(
            #"""
            {"id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","title":"Bread","source_url":null,"source_name":null,"notes":null,"cover_path":null,"status":"draft","version":1,"created_at":"2026-09-13T00:00:00Z","updated_at":"2026-09-13T00:00:00Z",
             "ingredients":[
               {"id":"00000000-0000-0000-0000-0000000000F1","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","position":0,"text":"flour"},
               {"id":"00000000-0000-0000-0000-0000000000F2","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","position":1,"text":"salt"}],
             "instructions":[
               {"id":"00000000-0000-0000-0000-0000000000E1","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","position":0,"text":"Mix."}],
             "recipe_folders":[]}
            """#.utf8
        )
    )
}

@MainActor
struct StableChildIDTests {
    @Test func editor_keeps_loaded_ingredient_ids() {
        let editor = RecipeEditorViewModel(recipe: breadRecipe())

        #expect(editor.writeValues(status: .draft).ingredients.map(\.id) == [flourID, saltID])
    }

    @Test func editor_keeps_loaded_instruction_ids() {
        let editor = RecipeEditorViewModel(recipe: breadRecipe())

        #expect(editor.writeValues(status: .draft).instructions.map(\.id) == [mixID])
    }

    @Test func reordered_ingredients_keep_their_ids() {
        let editor = RecipeEditorViewModel(recipe: breadRecipe())

        editor.ingredients.swapAt(0, 1)

        #expect(editor.writeValues(status: .draft).ingredients.map(\.id) == [saltID, flourID])
    }

    @Test func new_ingredient_keeps_its_id_across_writes() {
        let editor = RecipeEditorViewModel(recipe: breadRecipe())
        editor.ingredients.append(.init())

        let first = editor.writeValues(status: .draft).ingredients.last?.id
        let second = editor.writeValues(status: .draft).ingredients.last?.id

        #expect(first != nil)
        #expect(first == second)
    }

    @Test func new_instruction_keeps_its_id_across_writes() {
        let editor = RecipeEditorViewModel(recipe: breadRecipe())
        editor.instructions.append(.init())

        let first = editor.writeValues(status: .draft).instructions.last?.id
        let second = editor.writeValues(status: .draft).instructions.last?.id

        #expect(first == second)
    }

    @Test func reordering_is_unsaved_work() {
        let editor = RecipeEditorViewModel(recipe: breadRecipe())

        editor.ingredients.swapAt(0, 1)

        #expect(editor.isDirty)
    }

    @Test func swapping_two_identical_rows_is_unsaved_work() {
        let editor = RecipeEditorViewModel(recipe: breadRecipe())
        editor.ingredients[1].text = "flour"
        let snapshotEditor = editor.isDirty

        editor.ingredients.swapAt(0, 1)

        #expect(snapshotEditor)
        #expect(editor.isDirty)
    }

    @Test func recipe_write_sends_child_ids() throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase

        var recipe = breadRecipe()
        recipe.tags = ["Make ahead"]

        let body = try #require(
            JSONSerialization.jsonObject(with: encoder.encode(RecipeWrite(recipe: recipe))) as? [String: Any]
        )
        let ingredients = try #require(body["ingredients"] as? [[String: Any]])
        let instructions = try #require(body["instructions"] as? [[String: Any]])

        #expect(ingredients.map { $0["id"] as? String } == [flourID.uuidString, saltID.uuidString])
        #expect(instructions.map { $0["id"] as? String } == [mixID.uuidString])
        #expect(body["tags"] as? [String] == ["Make ahead"])
    }

    @Test func imported_draft_gives_every_child_its_own_id() {
        let imported = ImportedRecipe(
            sourceURL: "https://example.com/toast",
            sourceName: nil,
            title: "Toast",
            ingredients: [ImportedIngredient(text: "Bread"), ImportedIngredient(text: "Butter")],
            instructions: ["Toast.", "Butter."],
            imageURL: nil,
            warnings: []
        )
        let draft = imported.draft

        let ids = draft.ingredients.map(\.id) + draft.instructions.map(\.id)

        #expect(Set(ids).count == 4)
    }
}
