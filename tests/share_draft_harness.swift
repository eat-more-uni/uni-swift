// Pure Foundation payload test; NOT a build of the extension or its UI.
import Foundation

// SHARED_RECIPE

struct SharePayloadHarness {
// RECIPE_BODY

    static func encode(_ recipe: SharedRecipe) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(RecipeBody(recipe: recipe))
    }
}

@main
struct ShareDraftTests {
    static func main() throws {
        for complete in [false, true] {
            let recipe = SharedRecipe(
                sourceURL: "https://www.instagram.com/p/synthetic-fixture/",
                sourceName: "Synthetic fixture",
                title: complete ? "Toast" : nil,
                ingredients: complete ? [.init(text: "Bread", quantity: "1", unit: "slice")] : [],
                instructions: complete ? ["Toast the bread."] : [],
                imageURL: nil,
                notes: "Review before publishing.",
                warnings: complete ? [] : ["missing_title"]
            )
            let body = try JSONSerialization.jsonObject(with: SharePayloadHarness.encode(recipe)) as! [String: Any]
            guard body["status"] as? String == "draft",
                  body["source_url"] as? String == recipe.sourceURL,
                  body["notes"] as? String == recipe.notes,
                  (body["ingredients"] as? [[String: Any]])?.count == recipe.ingredients.count,
                  (body["instructions"] as? [[String: Any]])?.count == recipe.instructions.count
            else {
                print("FAIL: \(complete ? "complete" : "incomplete") extraction must encode a draft and preserve content")
                exit(1)
            }
            print("PASS: \(complete ? "complete" : "incomplete") extraction encodes a draft and preserves content")
        }
        print("RESULT: 2 payload cases passed; no network, no iOS build")
    }
}
