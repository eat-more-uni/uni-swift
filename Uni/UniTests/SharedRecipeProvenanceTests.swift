import Foundation
import Testing
@testable import Uni

struct SharedRecipeProvenanceTests {
    @Test func copyDraftCarriesSourceAndNewChildIdentity() throws {
        let recipe = try JSONDecoder().decode(SharedRecipe.self, from: Data("""
            {
              "id": "00000000-0000-0000-0000-000000000001",
              "title": "Toast", "ingredients": ["Bread"], "instructions": ["Toast it"],
              "cook": {"id": "00000000-0000-0000-0000-000000000002", "handle": "cook", "display_name": "Cook"},
              "tags": ["quick"], "origin": "import", "source_name": "External cook",
              "source_url": "https://example.invalid/toast"
            }
            """.utf8))
        let first = recipe.makeKitchenDraft()
        let second = recipe.makeKitchenDraft()
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let payload = try #require(JSONSerialization.jsonObject(with: encoder.encode(first)) as? [String: Any])

        #expect(recipe.origin == .imported)
        #expect(payload["copied_from_recipe_id"] as? String == recipe.id.uuidString)
        #expect(payload["status"] as? String == "draft")
        #expect(first.tags == ["quick"])
        #expect(first.ingredients.map(\.id) != second.ingredients.map(\.id))
        #expect(first.instructions.map(\.id) != second.instructions.map(\.id))
        #expect(payload["source_name"] == nil)
        #expect(payload["source_url"] == nil)
        #expect(payload["notes"] == nil)
    }

    private func decode(origin: String, sourceURL: String?, extra: String = "") throws -> SharedRecipe {
        let link = sourceURL.map { "\"\($0)\"" } ?? "null"
        return try JSONDecoder().decode(SharedRecipe.self, from: Data("""
            {
              "id": "00000000-0000-0000-0000-000000000001",
              "title": "Toast", "ingredients": ["Bread"], "instructions": ["Toast it"],
              "cook": {"id": "00000000-0000-0000-0000-000000000002", "handle": "cook", "display_name": "Cook"},
              "origin": "\(origin)", "source_url": \(link)\(extra)
            }
            """.utf8))
    }

    @Test func importedRecipeOffersImportInsteadOfCopying() throws {
        let linked = try decode(origin: "import", sourceURL: "https://example.invalid/toast")
        #expect(linked.isImported)
        #expect(linked.importItYourselfLink == "https://example.invalid/toast")
        let copied = try decode(origin: "copy", sourceURL: "https://example.invalid/toast")
        #expect(copied.isImported)
    }

    @Test func originalAndLinklessRecipesBehaveAsBefore() throws {
        let original = try decode(origin: "original", sourceURL: nil)
        #expect(!original.isImported)
        #expect(original.importItYourselfLink == nil)
        let namedOnly = try decode(origin: "copy", sourceURL: nil)
        #expect(!namedOnly.isImported)
        let unsafe = try decode(origin: "import", sourceURL: "javascript:alert(1)")
        #expect(unsafe.isImported)
        #expect(unsafe.importItYourselfLink == nil)
        #expect(unsafe.originalLink == nil)
        #expect(original.creditLines.isEmpty)
        let linked = try decode(origin: "import", sourceURL: "https://example.invalid/post")
        #expect(linked.originalLink?.absoluteString == "https://example.invalid/post")
    }

    @Test func creditNamesTheAdaptedCookAndSource() throws {
        let recipe = try decode(origin: "copy", sourceURL: nil,
                                extra: #", "adapted_from": "@cook", "source_name": "Grandma""#)
        #expect(recipe.creditLines == ["Adapted from @cook", "From Grandma"])
    }
}

struct ShareCoverTests {
    private struct Failure: Error {}

    private let thumbnail = Data("thumbnail".utf8)
    private let frame = Data("frame".utf8)
    private let remote = Data("remote".utf8)

    private func prepare(_ data: Data) throws -> Data { data }

    @Test func reelThumbnailIsTheCover() async {
        let outcome = await ShareCover.resolve(
            thumbnail: thumbnail, frame: frame, remote: { remote }, prepare: prepare
        )
        #expect(outcome == ShareCoverOutcome(data: thumbnail, warning: nil))
    }

    @Test func frameIsUsedWhenThumbnailCannotBeFetched() async {
        let outcome = await ShareCover.resolve(
            thumbnail: nil, frame: frame, remote: { throw Failure() }, prepare: prepare
        )
        #expect(outcome == ShareCoverOutcome(data: frame, warning: nil))
    }

    @Test func serverThumbnailLinkIsUsedBeforeFrame() async {
        let outcome = await ShareCover.resolve(
            thumbnail: nil, frame: frame, remote: { remote }, prepare: prepare
        )
        #expect(outcome == ShareCoverOutcome(data: remote, warning: nil))
    }

    @Test func missingCoverSavesWithWarning() async {
        let outcome = await ShareCover.resolve(
            thumbnail: nil, frame: nil, remote: nil, prepare: prepare
        )
        #expect(outcome.data == nil)
        #expect(outcome.warning != nil)
    }

    @MainActor @Test func saveWaitsForCoverStillLoading() async {
        let loader = ShareCoverLoader()
        let gate = AsyncStream<Void>.makeStream()
        let cover = thumbnail
        loader.start {
            for await _ in gate.stream { break }
            return ShareCoverOutcome(data: cover, warning: nil)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            gate.continuation.yield()
        }
        let outcome = await loader.outcome()
        #expect(outcome.data == cover)
    }

    @Test func reelPageReadsOpenGraphThumbnail() {
        let html = #"<meta property="og:image" content="https://scontent.cdninstagram.com/t.jpg"><meta property="og:description" content="x">"#
        #expect(ReelPage(html: html).thumbnailURL?.absoluteString == "https://scontent.cdninstagram.com/t.jpg")
        #expect(ReelPage(html: "<html></html>").thumbnailURL == nil)
    }
}
