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
}
